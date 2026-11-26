-- ============================================================================
-- 城脉·智枢 Phase 1 回滚脚本（逆序删除，仅删除本次迁移新增对象）
-- 不触碰原有 29 张业务表及其数据（仅删除新增的字段/索引/约束/视图/表）
-- ============================================================================
BEGIN;

DROP VIEW IF EXISTS v_project_status_stats;
DROP VIEW IF EXISTS v_conflict_type_stats;
DROP VIEW IF EXISTS v_unit_risk_stats;
DROP VIEW IF EXISTS v_monthly_projects;
DROP VIEW IF EXISTS v_approval_stats;

DROP INDEX IF EXISTS uq_conflict_active;
DROP INDEX IF EXISTS uq_pcr_current;
DROP INDEX IF EXISTS idx_project_status;
DROP INDEX IF EXISTS idx_project_applicant;
DROP INDEX IF EXISTS idx_project_plan_start;
DROP INDEX IF EXISTS idx_pp_pipeline;
DROP INDEX IF EXISTS idx_pipeline_owner;

ALTER TABLE pipeline DROP CONSTRAINT IF EXISTS chk_pipeline_depth;
ALTER TABLE plan_change DROP CONSTRAINT IF EXISTS chk_plan_change_status;

ALTER TABLE plan_change DROP COLUMN IF EXISTS status;
ALTER TABLE project_conflict DROP COLUMN IF EXISTS run_id;

DROP TABLE IF EXISTS plan_change_review;
DROP TABLE IF EXISTS conflict_detection_run;

COMMIT;
