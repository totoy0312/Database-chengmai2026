-- ============================================================================
-- 城脉·智枢 Phase 1 数据库迁移（幂等 + 事务内原子执行）
-- 新增：2 表、2 字段、2 CHECK、5 二级索引、2 部分唯一索引、5 视图
-- 全程 IF NOT EXISTS / DO 块守卫，重复执行不重复创建；整体事务，失败自动回滚
-- ============================================================================
BEGIN;

-- ---------------------------------------------------------------------------
-- 1. 冲突检测批次表（一次识别 = 一个批次，历史可追溯）
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS conflict_detection_run (
    run_id     BIGSERIAL PRIMARY KEY,
    project_id BIGINT NOT NULL REFERENCES project(project_id),
    run_by     BIGINT REFERENCES sys_user(user_id),
    run_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    note       TEXT
);

-- 2. project_conflict 增加 run_id（可空，兼容现有 mock 数据）
ALTER TABLE project_conflict ADD COLUMN IF NOT EXISTS run_id BIGINT REFERENCES conflict_detection_run(run_id);

-- ---------------------------------------------------------------------------
-- 3. 计划变更审核子表（plan_change 1:N plan_change_review，多轮审核）
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS plan_change_review (
    review_id    BIGSERIAL PRIMARY KEY,
    change_id    BIGINT NOT NULL REFERENCES plan_change(change_id),
    review_round INTEGER NOT NULL,
    reviewer_id  BIGINT REFERENCES sys_user(user_id),
    review_result VARCHAR(30) NOT NULL,             -- approved / rejected / supplement
    opinion      TEXT,
    reviewed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_current   BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_pcr_round UNIQUE (change_id, review_round),
    CONSTRAINT chk_pcr_result CHECK (review_result IN ('approved','rejected','supplement'))
);

-- 4. plan_change 增加 status（审核状态），默认 pending
ALTER TABLE plan_change ADD COLUMN IF NOT EXISTS status VARCHAR(30) NOT NULL DEFAULT 'pending';

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='chk_plan_change_status' AND conrelid='plan_change'::regclass) THEN
    ALTER TABLE plan_change ADD CONSTRAINT chk_plan_change_status CHECK (status IN ('pending','approved','rejected'));
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 5. 补充 CHECK：埋深可为空（待核实），非空必须为正
-- ---------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='chk_pipeline_depth' AND conrelid='pipeline'::regclass) THEN
    ALTER TABLE pipeline ADD CONSTRAINT chk_pipeline_depth CHECK (depth_m IS NULL OR depth_m > 0);
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 6. 二级索引（每个均有明确查询依据，见设计文档）
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_project_status     ON project(status);               -- 按状态过滤
CREATE INDEX IF NOT EXISTS idx_project_applicant  ON project(applicant_unit_id);    -- 数据权限(施工单位)
CREATE INDEX IF NOT EXISTS idx_project_plan_start ON project(planned_start);        -- 施工时间范围筛选
CREATE INDEX IF NOT EXISTS idx_pp_pipeline        ON project_pipeline(pipeline_id); -- 数据权限(权属单位)
CREATE INDEX IF NOT EXISTS idx_pipeline_owner     ON pipeline(owner_unit_id);       -- 数据权限(权属单位)

-- ---------------------------------------------------------------------------
-- 7. 部分唯一索引（去重）
--    冲突去重：同项目+类型+对象 在未关闭状态下只允许一条；
--    COALESCE 处理 NULL 对象，避免 NULL 不去重；已关闭冲突不在索引范围 → 可重新发生生成新记录
-- ---------------------------------------------------------------------------
CREATE UNIQUE INDEX IF NOT EXISTS uq_conflict_active ON project_conflict
    (project_id, type_id, COALESCE(related_object_type, ''), COALESCE(related_object_id, 0))
    WHERE status IN ('open','processing');

CREATE UNIQUE INDEX IF NOT EXISTS uq_pcr_current ON plan_change_review(change_id) WHERE is_current;

-- ---------------------------------------------------------------------------
-- 8. 统计视图（普通视图，口径见注释）
-- ---------------------------------------------------------------------------
-- 口径：所有项目（含已验收/历史），按状态分组计数
CREATE OR REPLACE VIEW v_project_status_stats AS
SELECT status, count(*) AS cnt FROM project GROUP BY status;

-- 口径：全量冲突按类型；total=含历史，open_cnt=未处理(open/processing)；
--       LEFT JOIN 保证没有冲突的类型也出现，每个冲突一行，无重复计数
CREATE OR REPLACE VIEW v_conflict_type_stats AS
SELECT ct.type_code, ct.type_name,
       count(pc.conflict_id) AS total,
       count(pc.conflict_id) FILTER (WHERE pc.status IN ('open','processing')) AS open_cnt
FROM conflict_type ct
LEFT JOIN project_conflict pc ON pc.type_id = ct.type_id
GROUP BY ct.type_code, ct.type_name;

-- 口径：各管线权属单位涉及的风险数 = 以该单位管线为冲突对象的未处理冲突数（C1/C2 空间/距离冲突）；
--       通过 related_object 精确关联到管线，避免"项目所有冲突归因到每家参与单位"的过度归因
CREATE OR REPLACE VIEW v_unit_risk_stats AS
SELECT u.unit_id, u.unit_name,
       count(pc.conflict_id) FILTER (WHERE pc.status IN ('open','processing')) AS open_risk_cnt
FROM owner_unit u
LEFT JOIN pipeline p          ON p.owner_unit_id = u.unit_id
LEFT JOIN project_conflict pc ON pc.related_object_type = 'pipeline'
                             AND pc.related_object_id = p.pipeline_id
WHERE u.org_category = 'pipeline_owner'
GROUP BY u.unit_id, u.unit_name;

-- 口径：按项目创建时间(created_at)统计每月新增项目数
CREATE OR REPLACE VIEW v_monthly_projects AS
SELECT to_char(created_at, 'YYYY-MM') AS month, count(*) AS cnt
FROM project
GROUP BY month;

-- 口径：全部审批记录；approval_rate=通过/总数(%)；avg_approval_seconds=通过审批的(审批时间-项目提交时间)平均秒数
CREATE OR REPLACE VIEW v_approval_stats AS
SELECT count(*) AS total_approvals,
       count(*) FILTER (WHERE approval_result = 'approved') AS approved_cnt,
       CASE WHEN count(*) > 0
            THEN round(100.0 * count(*) FILTER (WHERE approval_result = 'approved') / count(*), 1)
            ELSE 0 END AS approval_rate,
       round(avg(EXTRACT(EPOCH FROM (pa.approved_at - p.created_at)))
             FILTER (WHERE pa.approval_result = 'approved'), 0) AS avg_approval_seconds
FROM permit_approval pa
JOIN project p ON p.project_id = pa.project_id;

COMMIT;
