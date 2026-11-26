# 关键 SQL / 数据库变化 / 设计解释（分阶段累积）

> 每个功能三份材料：①关键 SQL ②数据库变化 ③设计解释。

---

## Phase 1：数据库层（索引 + 视图 + 约束 + 2 新表）

### ① 关键 SQL

**新增表（2 张）**
```sql
CREATE TABLE conflict_detection_run (          -- 冲突检测批次
    run_id     BIGSERIAL PRIMARY KEY,
    project_id BIGINT NOT NULL REFERENCES project(project_id),
    run_by     BIGINT REFERENCES sys_user(user_id),
    run_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    note       TEXT
);

CREATE TABLE plan_change_review (             -- 计划变更审核（多轮）
    review_id    BIGSERIAL PRIMARY KEY,
    change_id    BIGINT NOT NULL REFERENCES plan_change(change_id),
    review_round INTEGER NOT NULL,
    reviewer_id  BIGINT REFERENCES sys_user(user_id),
    review_result VARCHAR(30) NOT NULL,
    opinion      TEXT,
    reviewed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_current   BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_pcr_round UNIQUE (change_id, review_round),
    CONSTRAINT chk_pcr_result CHECK (review_result IN ('approved','rejected','supplement'))
);
```

**新增字段（2 个）**
```sql
ALTER TABLE project_conflict ADD COLUMN run_id BIGINT REFERENCES conflict_detection_run(run_id);
ALTER TABLE plan_change      ADD COLUMN status  VARCHAR(30) NOT NULL DEFAULT 'pending';
```

**新增 CHECK（2 个）**
```sql
ALTER TABLE pipeline    ADD CONSTRAINT chk_pipeline_depth    CHECK (depth_m IS NULL OR depth_m > 0);
ALTER TABLE plan_change ADD CONSTRAINT chk_plan_change_status CHECK (status IN ('pending','approved','rejected'));
```

**新增索引（5 二级 + 2 部分唯一）**
```sql
CREATE INDEX idx_project_status     ON project(status);
CREATE INDEX idx_project_applicant  ON project(applicant_unit_id);
CREATE INDEX idx_project_plan_start ON project(planned_start);
CREATE INDEX idx_pp_pipeline        ON project_pipeline(pipeline_id);
CREATE INDEX idx_pipeline_owner     ON pipeline(owner_unit_id);

-- 冲突去重：未关闭状态下的(项目+类型+对象)唯一，COALESCE 处理 NULL
CREATE UNIQUE INDEX uq_conflict_active ON project_conflict
  (project_id, type_id, COALESCE(related_object_type,''), COALESCE(related_object_id,0))
  WHERE status IN ('open','processing');
CREATE UNIQUE INDEX uq_pcr_current ON plan_change_review(change_id) WHERE is_current;
```

**新增视图（5 个，普通视图）**——见 `sql/06_migration.sql`，口径已在注释标明。

### ② 数据库变化

| 变化 | 明细 |
|------|------|
| 新增表 | conflict_detection_run、plan_change_review |
| 新增字段 | project_conflict.run_id（历史 7 条为 NULL）、plan_change.status（默认 pending） |
| 新增约束 | chk_pipeline_depth、chk_plan_change_status |
| 新增索引 | 5 个 B-tree + 2 个部分唯一索引 |
| 新增视图 | v_project_status_stats、v_conflict_type_stats、v_unit_risk_stats、v_monthly_projects、v_approval_stats |
| 数据影响 | **无**（仅新增对象，原 29 表 31 张业务表数据零改动） |

### ③ 设计解释

- **为什么 `uq_conflict_active` 用部分唯一索引（`WHERE status IN ('open','processing')`）而不是普通唯一索引？**
  普通唯一索引会把「已关闭/已解决」的历史冲突也纳入去重，导致同一冲突关闭后**永远无法重新发生**——历史追溯就断了。部分唯一索引只约束"未关闭"状态，冲突处理完毕后离开索引范围，日后重新触发可生成**新记录**，历史完整保留。

- **为什么用 `COALESCE(related_object_type,'')` / `COALESCE(related_object_id,0)`？**
  PostgreSQL 唯一索引中 `NULL != NULL`，若对象 ID 为 NULL，多条 NULL 记录不会被判重。COALESCE 把 NULL 映射到哨兵值（`''`/`0`），让"对象未知"的冲突也参与去重。已实测哨兵值与真实数据不冲突（对象类型非空、对象 ID 从 1 起）。

- **为什么 `plan_change_review` 做成子表（1:N）而不是在 `plan_change` 上加审核字段？**
  一次变更可能经历多轮审核（退回修改→再审）。单表方案只能存一次审核，无法追溯审核历史。子表支持多轮、保留每轮审核人/结果/时间/轮次，与既有 `pipeline_review_version` 风格一致。

- **为什么用普通视图而非物化视图？**
  当前数据量小、实时性优先；物化视图需要手动 `REFRESH`，有陈旧数据风险。统计口径通过视图注释固定，权限在接口层加 WHERE（视图本身是通用聚合）。

- **没有这些约束会怎样？**
  没有 `uq_conflict_active` → 重复检测产生重复冲突记录，数据冗余且评估历史错乱；没有 `chk_pipeline_depth` → 埋深可能被写负数；没有 `uq_pcr_current` → 一个变更出现多条"当前"审核，无法判断哪条生效。

---

## Phase 2-A：冲突识别落库

### ① 关键 SQL

**建检测批次**
```sql
INSERT INTO conflict_detection_run (project_id, run_by) VALUES (?, ?) RETURNING run_id;
```

**六类检测（返回对象 ID，而非仅展示名）**——核心是空间/距离/时间三类判断：
```sql
-- C1 空间相交（pipeline）：ST_Intersects 施工面 ∩ 管线线
SELECT 1 AS type_id, 'pipeline' AS obj_type, pl.pipeline_id AS obj_id, w.work_zone_id
FROM work_zone w JOIN pipeline pl ON ST_Intersects(w.work_geom, pl.pipeline_geom)
WHERE w.project_id = ?;

-- C2 安全距离（pipeline）：ST_DWithin 距离 < 规则阈值 且 不相交
... ON NOT ST_Intersects(...) AND ST_DWithin(geography, geography, (阈值来自 rule_version));

-- C3 时间重叠（project）：(start,end) OVERLAPS (start,end) 且空间邻近
... WHERE (p.planned_start,p.planned_end) OVERLAPS (other.planned_start,other.planned_end) AND (相交 或 DWithin 100m);

-- C4 交通（road/traffic）：ST_Intersects 施工面 ∩ 道路/交通设施
-- C5 敏感场所：ST_DWithin < 200m
-- C6 重复开挖：施工面 ∩ 近期已恢复路段
```

**去重检查（与 uq_conflict_active 语义一致）**
```sql
SELECT count(*) FROM project_conflict
WHERE project_id=? AND type_id=?
  AND COALESCE(related_object_type,'') = COALESCE(?,'')
  AND COALESCE(related_object_id,0)  = COALESCE(?,0)
  AND status IN ('open','processing');
```

**写冲突 + 评估**
```sql
INSERT INTO project_conflict (project_id, type_id, related_object_type, related_object_id, work_zone_id, status, run_id)
VALUES (?, ?, ?, ?, ?, 'open', ?) RETURNING conflict_id;
INSERT INTO conflict_assessment (conflict_id, version_id, result, reason, assessed_by)
VALUES (?, ?, 'risk_found', '自动识别', ?);
```

### ② 数据库变化（实测）

| 表 | 变化 |
|----|------|
| conflict_detection_run | 每次检测 +1 条批次 |
| project_conflict | 检测出**新**冲突才插入（501 检测：+5 条 308-312）；已存在的未关闭冲突**跳过不覆盖** |
| conflict_assessment | 每个新冲突 +1 条评估（记录规则版本） |

实测：首次检测 501 → `total_detected=10, new=5, existing=5`；二次检测 → `new=0, existing=10`（去重生效）。

### ③ 设计解释

- **为什么"先查重再插入"还要配唯一索引？** 查重逻辑解决常规去重；`uq_conflict_active` 是**并发兜底**——两个检测事务同时判断"不存在"并各自 INSERT 时，唯一索引让其中一个报错回滚，防止并发重复。
- **为什么整段用 `@Transactional`？** 建批次 + 写冲突 + 写评估必须原子：若中途失败，不能出现"有批次没冲突"或"有冲突没评估"的半截状态。
- **为什么冲突记录带 `run_id`？** 一次检测=一个批次，可追溯"这条冲突是哪次识别出来的"，历史结果和评估记录都保留。
- **为什么评估要记录 `version_id`？** 判断依据（规则版本/阈值）必须可追溯；规则升级后，历史评估仍指向当时的版本，不被覆盖。

---

## Phase 2-B：计划变更审核

### ① 关键 SQL

**提交变更申请（只建申请，不更新正式计划）**
```sql
INSERT INTO plan_change (project_id, original_start, original_end, new_start, new_end, reason, changed_by)
VALUES (?, ?, ?, ?::timestamptz, ?::timestamptz, ?, ?) RETURNING change_id;
-- status 默认 'pending'
```

**审核变更（事务 + 行锁 + 条件更新）**
```sql
-- 1) 行锁，防并发审核
SELECT * FROM plan_change WHERE change_id = ? FOR UPDATE;

-- 2) 条件检查：仅 pending 可审（防止重复审核）
--    （Java 里判断 status != 'pending' 则返回 400）

-- 3) 旧当前审核置非当前
UPDATE plan_change_review SET is_current = FALSE WHERE change_id = ? AND is_current;

-- 4) 新审核轮次自增
INSERT INTO plan_change_review (change_id, review_round, reviewer_id, review_result, opinion, is_current)
SELECT ?, COALESCE(max(review_round),0)+1, ?, ?, ?, TRUE FROM plan_change_review WHERE change_id = ?;

-- 5) 更新变更状态
UPDATE plan_change SET status = ? WHERE change_id = ?;

-- 6) 仅 approved 才更新正式计划（同一事务）
UPDATE project SET planned_start = ?, planned_end = ?, updated_at = now() WHERE project_id = ?;
```

### ② 数据库变化（实测）

| 表 | 变化 |
|----|------|
| plan_change | +1 变更申请（status=pending） |
| plan_change_review | +1 审核记录（review_round=1, approved, is_current=t） |
| project.planned_start/end | **仅审核通过后更新**（11-25~12-05 → 12-01~12-15） |

实测：提交后正式计划不变；审核通过后更新；重复审核返回 `400 该变更已审核，当前状态：approved`。

### ③ 设计解释

- **为什么用 `SELECT ... FOR UPDATE` 行锁？** 两个审批人同时审核同一变更时，后到的事务阻塞在锁上，前一个提交后，后一个读到 `status='approved'` 从而被条件检查拒绝——防止并发重复审核。
- **为什么用条件更新（`status='pending'` 才可审）？** 这是"乐观"兜底：即使没有行锁，重复审核也会因状态已变更而被拒。行锁+条件更新双重保证。
- **为什么"审核通过 + 更新正式计划"必须在同一事务？** 原子性：不能出现"审核记录写了但正式计划没更新"或反过来。任一步失败整体回滚。
- **为什么不提交申请时就更新计划？** 变更未经审核不能影响正式计划，否则驳回后正式计划已被改错、历史不一致。
- **为什么用 `plan_change_review` 子表？** 一次变更多轮审核（退回修改→再审），每轮审核人/结果/意见/时间都保留，历史可追溯。

---

## Phase 2-C：高级查询 + 数据权限

### ① 关键 SQL（动态拼接，全部在后端执行）

```sql
-- 管线类型：EXISTS 判断存在性（避免 JOIN 放大行数）
EXISTS (SELECT 1 FROM project_pipeline pp2 JOIN pipeline pl2 ON pl2.pipeline_id = pp2.pipeline_id
        WHERE pp2.project_id = p.project_id AND pl2.pipeline_type = ?)

-- 冲突类型：EXISTS
EXISTS (SELECT 1 FROM project_conflict pc2 JOIN conflict_type ct2 ON ct2.type_id = pc2.type_id
        WHERE pc2.project_id = p.project_id AND ct2.type_code = ?)

-- 施工时间范围（重叠语义：项目工期与 [from,to] 有交集）
p.planned_end >= ?::timestamptz AND p.planned_start <= ?::timestamptz

-- 数据权限
-- 施工单位：只看本单位
p.applicant_unit_id = (SELECT org_id FROM sys_user WHERE username = ?)
-- 权属单位：只看涉及自身管线的工程（JOIN project_pipeline → pipeline）
pl.owner_unit_id = (SELECT org_id FROM sys_user WHERE username = ?)
-- 分页
ORDER BY p.project_id LIMIT ? OFFSET ?
```

### ② 数据库变化

**无**（纯只读查询，不写任何表）。

### ③ 设计解释

- **为什么用 `EXISTS` 而不是 `JOIN`？** 一个项目可能关联多条管线/多个冲突，`JOIN` 会把一行项目放大成多行（需 `DISTINCT` 去重且计数易错）；`EXISTS` 只判断"是否存在"，语义清晰、无重复、性能更优（短路）。
- **为什么查询必须在后端而非前端过滤？** 前端过滤需先加载全部数据；后端过滤只传输符合条件的行，分页 + 条件组合下数据量可控。
- **为什么数据权限写进 WHERE？** 所有查询（列表、高级查询、统计）统一在 SQL 层过滤，避免"接口 A 过滤了、接口 B 漏过滤"的安全漏洞。
- **为什么分页用 LIMIT/OFFSET？** 数据量大时只取一页，COUNT(DISTINCT) 单独算总数。

---

## Phase 2-D：数据质量检查 / 统计接口 / 数据字典

### ① 关键 SQL

**数据质量检查（两类）**
```sql
-- A. 数据库约束（schema 已强制，统计数量）
SELECT count(*) FROM information_schema.table_constraints WHERE table_schema='public' AND constraint_type IN ('PRIMARY KEY','FOREIGN KEY','UNIQUE');

-- B. 业务质量（查询报告，非约束）——用 NOT EXISTS 找缺失关联
SELECT count(*) FROM project p WHERE NOT EXISTS (SELECT 1 FROM work_zone w WHERE w.project_id=p.project_id);   -- 缺施工区
SELECT count(*) FROM project p WHERE NOT EXISTS (SELECT 1 FROM project_pipeline pp WHERE pp.project_id=p.project_id); -- 缺管线
SELECT count(*) FROM pipeline WHERE depth_m IS NULL;   -- 埋深待核实（合法状态）
SELECT count(*) FROM project_conflict WHERE status IN ('open','processing') AND detected_at < now() - interval '30 days'; -- 长期未处理
```

**统计接口（聚合 + 数据权限 scope）**
```sql
-- 数据权限：施工单位 / 权属单位各自限定 project_id 列（col 随表别名变化，避免歧义）
AND {col} IN (SELECT project_id FROM project WHERE applicant_unit_id = (SELECT org_id FROM sys_user WHERE username = ?))
AND {col} IN (SELECT pp.project_id FROM project_pipeline pp JOIN pipeline pl ON pl.pipeline_id=pp.pipeline_id WHERE pl.owner_unit_id = (SELECT org_id FROM sys_user WHERE username = ?))

-- 审批通过率 / 平均耗时（聚合）
SELECT count(*), count(*) FILTER (WHERE approval_result='approved'),
       round(100.0*count(*) FILTER (WHERE approval_result='approved')/count(*),1),
       round(avg(EXTRACT(EPOCH FROM (pa.approved_at - p.created_at))) FILTER (WHERE pa.approval_result='approved'),0)
FROM permit_approval pa JOIN project p ON p.project_id=pa.project_id;
```

**数据字典（从元数据实时读，非手写）**
```sql
SELECT table_name FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE';
SELECT table_name, column_name, data_type, is_nullable FROM information_schema.columns WHERE table_schema='public';
-- 主键/外键/唯一：information_schema.table_constraints + key_column_usage
```

### ② 数据库变化

**无**（三个接口全部只读，不写任何表）。

### ③ 设计解释

- **为什么数据质量分"约束"和"业务"两类？** 主键/外键/唯一/CHECK 由 schema 强制（写入即校验）；埋深缺失、缺失关联、长期未处理等是业务语义，无法用约束表达，只能查询报告。
- **为什么埋深缺失标"待核实"而非"非法"？** 未知 ≠ 错误，是合法业务状态，需人工补充核实，不能强制要求填值（`depth_m IS NULL OR depth_m > 0` 的 CHECK 体现了这点）。
- **为什么统计接口要带数据权限 scope？** 否则施工单位能通过统计接口算出其他单位的数据，绕过列表权限。
- **为什么 scope 用 `{col}` 参数化而非写死 `project_id`？** 不同统计查询的表别名不同（p/pc/pa），写死会产生列歧义（实测 permit_approval JOIN project 时 `project_id` 歧义报错）。
- **为什么数据字典从 information_schema 读？** 保证与真实库结构一致，不手写一套可能过时的字典。
