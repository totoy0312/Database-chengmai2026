-- ============================================================================
-- 城脉·智枢 —— 城市道路工程时空协同与风险决策平台
-- 建库脚本 v1（PostgreSQL 16 + PostGIS 3）
--
-- 范围：核心必须实现 25 表 + 交通影响 2 表 + 道路恢复验收 1 表 = 28 表
--   （road_restoration 为补全「恢复验收」闭环 + 支撑 C6 重复开挖冲突而纳入）
-- 扩展表（本期不做，仅保留设计）：work_phase / phase_dependency /
--   environmental_rule / coordination_task / project_coordination /
--   safety_change_notice / construction_acknowledgement / work_control_record
--
-- 空间约定：
--   * 统一 SRID=4326（WGS84，便于对接 OSM/Leaflet）
--   * 米级距离计算一律用 geography 投影（geom::geography），禁止直接拿经纬度差当米
--   * 几何列均建 GiST 索引
--
-- 用法：
--   createdb chengmai && psql -d chengmai -c 'CREATE EXTENSION IF NOT EXISTS postgis;'
--   psql -d chengmai -f 01_schema.sql
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS postgis;

-- 幂等：按反向依赖顺序删除旧表（便于反复重建）
DROP TABLE IF EXISTS approval_review       CASCADE;
DROP TABLE IF EXISTS traffic_control_plan  CASCADE;
DROP TABLE IF EXISTS traffic_impact_assessment CASCADE;
DROP TABLE IF EXISTS road_restoration      CASCADE;
DROP TABLE IF EXISTS plan_change           CASCADE;
DROP TABLE IF EXISTS audit_log             CASCADE;
DROP TABLE IF EXISTS permit_approval       CASCADE;
DROP TABLE IF EXISTS pipeline_review_version CASCADE;
DROP TABLE IF EXISTS pipeline_review       CASCADE;
DROP TABLE IF EXISTS conflict_resolution   CASCADE;
DROP TABLE IF EXISTS conflict_assessment   CASCADE;
DROP TABLE IF EXISTS project_conflict      CASCADE;
DROP TABLE IF EXISTS rule_version          CASCADE;
DROP TABLE IF EXISTS conflict_rule         CASCADE;
DROP TABLE IF EXISTS conflict_type         CASCADE;
DROP TABLE IF EXISTS project_pipeline_segment CASCADE;
DROP TABLE IF EXISTS project_pipeline      CASCADE;
DROP TABLE IF EXISTS project_schedule      CASCADE;
DROP TABLE IF EXISTS work_zone             CASCADE;
DROP TABLE IF EXISTS project_document      CASCADE;
DROP TABLE IF EXISTS project               CASCADE;
DROP TABLE IF EXISTS traffic_facility      CASCADE;
DROP TABLE IF EXISTS sensitive_place       CASCADE;
DROP TABLE IF EXISTS pipeline              CASCADE;
DROP TABLE IF EXISTS road_segment          CASCADE;
DROP TABLE IF EXISTS sys_user_role         CASCADE;
DROP TABLE IF EXISTS sys_role              CASCADE;
DROP TABLE IF EXISTS sys_user              CASCADE;
DROP TABLE IF EXISTS owner_unit            CASCADE;

-- ============================================================================
-- 一、基础与组织
-- ============================================================================

-- 组织/单位主表。v1 设计决策：将 owner_unit 泛化为统一组织表，
-- 用 org_category 区分 施工单位/管线权属单位/审批部门/交通部门，
-- unit_type 仅对管线权属单位有意义（燃气/供水/通信/电力等）。
-- 这样 sys_user、project、pipeline 的「所属组织」都指向同一张表，避免多套单位表。
CREATE TABLE owner_unit (
    unit_id        BIGSERIAL PRIMARY KEY,
    unit_name      VARCHAR(150) NOT NULL,
    org_category   VARCHAR(30)  NOT NULL,           -- construction / pipeline_owner / approval_dept / traffic_dept
    unit_type      VARCHAR(40),                     -- 管线细分：燃气/供水/通信/电力；其他组织为空
    contact_name   VARCHAR(80),
    contact_phone  VARCHAR(30),
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT chk_owner_unit_category CHECK (org_category IN ('construction','pipeline_owner','approval_dept','traffic_dept'))
);

CREATE TABLE sys_user (
    user_id        BIGSERIAL PRIMARY KEY,
    username       VARCHAR(50)  NOT NULL UNIQUE,
    password_hash  VARCHAR(255) NOT NULL,           -- 存哈希，不存明文
    real_name      VARCHAR(50)  NOT NULL,
    org_id         BIGINT       NOT NULL REFERENCES owner_unit(unit_id),
    phone          VARCHAR(30),
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE sys_role (
    role_id        BIGSERIAL PRIMARY KEY,
    role_code      VARCHAR(50)  NOT NULL UNIQUE,    -- CONSTRUCTION / PIPELINE_OWNER / APPROVER / TRAFFIC / ADMIN / AUDITOR
    role_name      VARCHAR(100) NOT NULL,
    description    TEXT
);

CREATE TABLE sys_user_role (
    user_id        BIGINT NOT NULL REFERENCES sys_user(user_id),
    role_id        BIGINT NOT NULL REFERENCES sys_role(role_id),
    PRIMARY KEY (user_id, role_id)
);

-- ============================================================================
-- 二、空间与设施
-- ============================================================================

CREATE TABLE road_segment (
    segment_id     BIGSERIAL PRIMARY KEY,
    road_name      VARCHAR(150) NOT NULL,
    road_geom      geometry(LineString, 4326) NOT NULL,   -- 中心线；分析占用时可另存道路面
    road_grade     VARCHAR(30),                           -- 快速路/主干路/次干路/支路
    lane_count     SMALLINT,
    road_width_m   NUMERIC(6,2),                          -- 米
    speed_limit    SMALLINT,                              -- km/h
    pass_attr      VARCHAR(50),
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE pipeline (
    pipeline_id         BIGSERIAL PRIMARY KEY,
    pipeline_code       VARCHAR(50)  NOT NULL UNIQUE,
    pipeline_type       VARCHAR(40)  NOT NULL,            -- 燃气/供水/通信/电力/雨水/污水
    owner_unit_id       BIGINT       NOT NULL REFERENCES owner_unit(unit_id),
    pipeline_geom       geometry(LineString, 4326) NOT NULL,
    depth_m             NUMERIC(6,2),                     -- 埋深(米)，可空表示待核实
    diameter_mm         INTEGER,
    data_accuracy       VARCHAR(30),                      -- 位置精度
    data_source         VARCHAR(100),
    verification_status VARCHAR(30)  NOT NULL DEFAULT 'pending',  -- verified / pending / disputed
    collected_at        TIMESTAMPTZ,
    created_at          TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT chk_pipeline_verify CHECK (verification_status IN ('verified','pending','disputed'))
);

CREATE TABLE sensitive_place (
    place_id       BIGSERIAL PRIMARY KEY,
    place_name     VARCHAR(150) NOT NULL,
    place_geom     geometry(Point, 4326) NOT NULL,        -- 点；按需可改 Polygon
    place_type     VARCHAR(40)  NOT NULL,                 -- 学校/医院/居民区
    manage_unit    VARCHAR(150),
    impact_attr    VARCHAR(200),
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE traffic_facility (
    facility_id    BIGSERIAL PRIMARY KEY,
    facility_name  VARCHAR(150) NOT NULL,
    facility_geom  geometry(Point, 4326) NOT NULL,
    facility_type  VARCHAR(40)  NOT NULL,                 -- 公交站/路口/信号灯/出入口/人行通道
    function_desc  VARCHAR(200),
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- ============================================================================
-- 三、工程与计划
-- ============================================================================

CREATE TABLE project (
    project_id         BIGSERIAL PRIMARY KEY,
    project_no         VARCHAR(50)  NOT NULL UNIQUE,
    project_name       VARCHAR(200) NOT NULL,
    applicant_unit_id  BIGINT       NOT NULL REFERENCES owner_unit(unit_id),  -- 施工单位
    applicant_user_id  BIGINT       NOT NULL REFERENCES sys_user(user_id),    -- 提交人
    project_type       VARCHAR(50)  NOT NULL,           -- 新建/拓宽/铺设/翻修/维修/占道开挖
    location_desc      VARCHAR(200),
    planned_start      TIMESTAMPTZ  NOT NULL,
    planned_end        TIMESTAMPTZ  NOT NULL,
    status             VARCHAR(30)  NOT NULL DEFAULT 'draft',
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT chk_project_status CHECK (status IN ('draft','submitted','under_review','approved','rejected','in_construction','suspended','completed','accepted')),
    CONSTRAINT chk_project_time   CHECK (planned_end >= planned_start)
);

CREATE TABLE project_document (
    document_id    BIGSERIAL PRIMARY KEY,
    project_id     BIGINT      NOT NULL REFERENCES project(project_id),
    doc_type       VARCHAR(50) NOT NULL,
    file_uri       TEXT        NOT NULL,
    version_no     INTEGER     NOT NULL DEFAULT 1,
    uploaded_by    BIGINT      NOT NULL REFERENCES sys_user(user_id),
    uploaded_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    audit_status   VARCHAR(30) NOT NULL DEFAULT 'pending',
    CONSTRAINT chk_doc_version CHECK (version_no >= 1)
);

CREATE TABLE work_zone (
    work_zone_id   BIGSERIAL PRIMARY KEY,
    project_id     BIGINT      NOT NULL REFERENCES project(project_id),
    zone_name      VARCHAR(100) NOT NULL,
    work_geom      geometry(Polygon, 4326) NOT NULL,     -- 施工/占用范围
    closed_geom    geometry(Polygon, 4326),              -- 封闭范围，可空
    work_type      VARCHAR(50) NOT NULL,                 -- 开挖/铺设/翻修/维修
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE project_schedule (
    schedule_id    BIGSERIAL PRIMARY KEY,
    project_id     BIGINT      NOT NULL REFERENCES project(project_id),
    work_zone_id   BIGINT      REFERENCES work_zone(work_zone_id),  -- 关联具体施工区域
    activity_type  VARCHAR(50) NOT NULL,
    planned_start  TIMESTAMPTZ NOT NULL,
    planned_end    TIMESTAMPTZ NOT NULL,
    daily_start    TIME,                                   -- 每日作业时段起
    daily_end      TIME,                                   -- 每日作业时段止
    status         VARCHAR(30) NOT NULL DEFAULT 'planned',
    CONSTRAINT chk_schedule_time CHECK (planned_end >= planned_start)
);

CREATE TABLE project_pipeline (
    project_pipeline_id BIGSERIAL PRIMARY KEY,
    project_id     BIGINT      NOT NULL REFERENCES project(project_id),
    pipeline_id    BIGINT      NOT NULL REFERENCES pipeline(pipeline_id),
    relation_status VARCHAR(30) NOT NULL DEFAULT 'pending_check',  -- related / not_related / pending_check
    check_status   VARCHAR(30) NOT NULL DEFAULT 'pending',         -- pending / passed / needs_review
    risk_level     VARCHAR(20),
    checked_at     TIMESTAMPTZ,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_project_pipeline  UNIQUE (project_id, pipeline_id),
    CONSTRAINT chk_pp_relation CHECK (relation_status IN ('related','not_related','pending_check')),
    CONSTRAINT chk_pp_check    CHECK (check_status IN ('pending','passed','needs_review'))
);

CREATE TABLE project_pipeline_segment (
    segment_id      BIGSERIAL PRIMARY KEY,
    project_pipeline_id BIGINT   NOT NULL REFERENCES project_pipeline(project_pipeline_id),
    segment_no      VARCHAR(40) NOT NULL,
    segment_geom    geometry(LineString, 4326),           -- 受影响区段
    planned_start   TIMESTAMPTZ,
    planned_end     TIMESTAMPTZ,
    check_status    VARCHAR(30) NOT NULL DEFAULT 'pending',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_pp_segment UNIQUE (project_pipeline_id, segment_no),
    CONSTRAINT chk_seg_time CHECK (planned_end IS NULL OR planned_start IS NULL OR planned_end >= planned_start)
);

-- ============================================================================
-- 四、规则与冲突
-- ============================================================================

CREATE TABLE conflict_type (
    type_id        BIGSERIAL PRIMARY KEY,
    type_code      VARCHAR(30)  NOT NULL UNIQUE,          -- C1..C8
    type_name      VARCHAR(100) NOT NULL,
    category       VARCHAR(50),                           -- 空间/安全距离/时间/交通/环境/重复开挖/工序/版本
    description    TEXT
);

CREATE TABLE conflict_rule (
    rule_id        BIGSERIAL PRIMARY KEY,
    rule_code      VARCHAR(50)  NOT NULL UNIQUE,
    rule_name      VARCHAR(150) NOT NULL,
    type_id        BIGINT       NOT NULL REFERENCES conflict_type(type_id),
    object_type    VARCHAR(40)  NOT NULL,                 -- pipeline / road / traffic / sensitive_place / project
    condition_desc TEXT,                                  -- 适用条件
    severity       VARCHAR(20),                           -- low / medium / high
    handling       TEXT,
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE rule_version (
    version_id         BIGSERIAL PRIMARY KEY,
    rule_id            BIGINT       NOT NULL REFERENCES conflict_rule(rule_id),
    version_no         INTEGER      NOT NULL,
    threshold_value    NUMERIC(12,3),                     -- 阈值(如安全距离米)
    threshold_unit     VARCHAR(20),                       -- m 等
    condition_config   JSONB        NOT NULL,             -- 规则条件配置快照
    source_reference   TEXT,                              -- 依据来源
    verification_status VARCHAR(30) NOT NULL DEFAULT 'pending',  -- verified / pending / expired
    effective_at       TIMESTAMPTZ  NOT NULL,
    expires_at         TIMESTAMPTZ,
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_rule_version UNIQUE (rule_id, version_no),
    CONSTRAINT chk_rv_verify   CHECK (verification_status IN ('verified','pending','expired'))
);

CREATE TABLE project_conflict (
    conflict_id        BIGSERIAL PRIMARY KEY,
    project_id         BIGINT      NOT NULL REFERENCES project(project_id),
    type_id            BIGINT      NOT NULL REFERENCES conflict_type(type_id),
    related_object_type VARCHAR(40),                      -- 多态：pipeline / road / traffic / sensitive_place / project
    related_object_id  BIGINT,                            -- 多态对象 id（无 FK，见关系模式说明）
    work_zone_id       BIGINT      REFERENCES work_zone(work_zone_id),
    status             VARCHAR(30) NOT NULL DEFAULT 'open',  -- open / processing / resolved / closed
    detected_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE conflict_assessment (
    assessment_id  BIGSERIAL PRIMARY KEY,
    conflict_id    BIGINT      NOT NULL REFERENCES project_conflict(conflict_id),
    version_id     BIGINT      NOT NULL REFERENCES rule_version(version_id),
    input_snapshot JSONB,                                 -- 输入数据快照
    result         VARCHAR(30) NOT NULL,                  -- risk_found / manual_review / insufficient_data / no_conflict
    reason         TEXT,
    assessed_by    BIGINT      REFERENCES sys_user(user_id),
    assessed_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_assess_result CHECK (result IN ('risk_found','manual_review','insufficient_data','no_conflict'))
);

CREATE TABLE conflict_resolution (
    resolution_id      BIGSERIAL PRIMARY KEY,
    conflict_id        BIGINT   NOT NULL REFERENCES project_conflict(conflict_id),
    responsible_unit_id BIGINT  NOT NULL REFERENCES owner_unit(unit_id),
    measure            TEXT     NOT NULL,
    deadline           TIMESTAMPTZ,
    submit_result      TEXT,
    reviewed_by        BIGINT   REFERENCES sys_user(user_id),
    review_conclusion  VARCHAR(30),                       -- passed / rejected
    reviewed_at        TIMESTAMPTZ,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================================
-- 五、审核与审批
-- ============================================================================

CREATE TABLE pipeline_review (
    review_id          BIGSERIAL PRIMARY KEY,
    project_pipeline_id BIGINT  NOT NULL REFERENCES project_pipeline(project_pipeline_id),
    review_unit_id     BIGINT   NOT NULL REFERENCES owner_unit(unit_id),
    status             VARCHAR(30) NOT NULL DEFAULT 'pending',  -- pending / approved / rejected / supplement / conditional
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_pp_review_unit UNIQUE (project_pipeline_id, review_unit_id)
);

CREATE TABLE pipeline_review_version (
    review_version_id BIGSERIAL PRIMARY KEY,
    review_id         BIGINT      NOT NULL REFERENCES pipeline_review(review_id),
    review_round      INTEGER     NOT NULL,
    opinion           TEXT,
    conclusion        VARCHAR(30) NOT NULL,               -- approved / rejected / supplement / conditional
    submitted_by      BIGINT      NOT NULL REFERENCES sys_user(user_id),
    submitted_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_current        BOOLEAN     NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_review_round      UNIQUE (review_id, review_round),
    CONSTRAINT chk_review_conclusion CHECK (conclusion IN ('approved','rejected','supplement','conditional'))
);
-- 条件约束：每个 review 至多一条「当前」审核版本
CREATE UNIQUE INDEX uq_review_current ON pipeline_review_version(review_id) WHERE is_current;

CREATE TABLE permit_approval (
    approval_id     BIGSERIAL PRIMARY KEY,
    project_id      BIGINT      NOT NULL REFERENCES project(project_id),
    approver_id     BIGINT      NOT NULL REFERENCES sys_user(user_id),
    approval_round  INTEGER     NOT NULL DEFAULT 1,
    approval_result VARCHAR(30) NOT NULL,                 -- approved / rejected / supplement
    approval_basis  TEXT        NOT NULL,
    approved_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_current      BOOLEAN     NOT NULL DEFAULT TRUE,
    CONSTRAINT chk_approval_result CHECK (approval_result IN ('approved','rejected','supplement'))
);
-- 条件约束：每个项目至多一条「当前有效」审批
CREATE UNIQUE INDEX uq_approval_current ON permit_approval(project_id) WHERE is_current;

CREATE TABLE approval_review (
    approval_id       BIGINT NOT NULL REFERENCES permit_approval(approval_id),
    review_version_id BIGINT NOT NULL REFERENCES pipeline_review_version(review_version_id),
    PRIMARY KEY (approval_id, review_version_id)
);

-- ============================================================================
-- 六、交通影响与道路恢复（重点扩展，纳入 v1 闭环）
-- ============================================================================

CREATE TABLE traffic_impact_assessment (
    assessment_id  BIGSERIAL PRIMARY KEY,
    project_id     BIGINT   NOT NULL REFERENCES project(project_id),
    work_zone_id   BIGINT   REFERENCES work_zone(work_zone_id),
    road_segment_id BIGINT  REFERENCES road_segment(segment_id),
    facility_id    BIGINT   REFERENCES traffic_facility(facility_id),
    basis          TEXT,
    result         VARCHAR(30) NOT NULL,                  -- impacted / not_impacted / manual_review
    assessed_by    BIGINT   REFERENCES sys_user(user_id),
    assessed_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_tia_result CHECK (result IN ('impacted','not_impacted','manual_review'))
);

CREATE TABLE traffic_control_plan (
    plan_id          BIGSERIAL PRIMARY KEY,
    project_id       BIGINT       NOT NULL REFERENCES project(project_id),
    plan_name        VARCHAR(150) NOT NULL,
    detour_route     TEXT,                                -- 绕行路线
    fence_layout     TEXT,                                -- 围挡布设
    traffic_sign     TEXT,                                -- 交通标志
    staff_arrangement TEXT,                               -- 人员安排
    plan_version     INTEGER      NOT NULL DEFAULT 1,
    status           VARCHAR(30)  NOT NULL DEFAULT 'draft',
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE road_restoration (
    restoration_id   BIGSERIAL PRIMARY KEY,
    project_id       BIGINT   NOT NULL REFERENCES project(project_id),
    road_segment_id  BIGINT   REFERENCES road_segment(segment_id),
    restore_desc     TEXT,                                -- 路面恢复情况
    accepted_by      BIGINT   REFERENCES sys_user(user_id),
    accept_conclusion VARCHAR(30),                        -- passed / failed
    defect_rectify   TEXT,                                -- 缺陷整改
    recheck_result   VARCHAR(30),                         -- 复验结果
    accepted_at      TIMESTAMPTZ,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 施工计划变更：保存原计划与新计划，变更后需重新识别冲突/审核
CREATE TABLE plan_change (
    change_id      BIGSERIAL PRIMARY KEY,
    project_id     BIGINT      NOT NULL REFERENCES project(project_id),
    original_start TIMESTAMPTZ NOT NULL,
    original_end   TIMESTAMPTZ NOT NULL,
    new_start      TIMESTAMPTZ NOT NULL,
    new_end        TIMESTAMPTZ NOT NULL,
    reason         TEXT,
    changed_by     BIGINT      REFERENCES sys_user(user_id),
    changed_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    recheck_needed BOOLEAN     NOT NULL DEFAULT TRUE,
    CONSTRAINT chk_plan_change_time CHECK (new_end >= new_start)
);

-- ============================================================================
-- 七、审计
-- ============================================================================

CREATE TABLE audit_log (
    log_id         BIGSERIAL PRIMARY KEY,
    operator_id    BIGINT      NOT NULL REFERENCES sys_user(user_id),
    operation_type VARCHAR(30) NOT NULL,                  -- INSERT / UPDATE / DELETE / APPROVE
    target_table   VARCHAR(80) NOT NULL,
    target_id      VARCHAR(100) NOT NULL,
    operation_time TIMESTAMPTZ NOT NULL DEFAULT now(),
    before_data    JSONB,
    after_data     JSONB
);

-- ============================================================================
-- 空间索引（GiST）
-- ============================================================================
CREATE INDEX idx_road_geom      ON road_segment     USING GIST (road_geom);
CREATE INDEX idx_pipeline_geom  ON pipeline         USING GIST (pipeline_geom);
CREATE INDEX idx_work_geom      ON work_zone        USING GIST (work_geom);
CREATE INDEX idx_place_geom     ON sensitive_place  USING GIST (place_geom);
CREATE INDEX idx_facility_geom  ON traffic_facility USING GIST (facility_geom);
CREATE INDEX idx_segment_geom   ON project_pipeline_segment USING GIST (segment_geom);

-- 常用查询辅助索引
CREATE INDEX idx_work_zone_project   ON work_zone(project_id);
CREATE INDEX idx_conflict_project    ON project_conflict(project_id);
CREATE INDEX idx_conflict_type       ON project_conflict(type_id);
CREATE INDEX idx_assessment_conflict ON conflict_assessment(conflict_id);
CREATE INDEX idx_resolution_conflict ON conflict_resolution(conflict_id);
CREATE INDEX idx_review_pp           ON pipeline_review(project_pipeline_id);
CREATE INDEX idx_audit_target        ON audit_log(target_table, target_id);
