-- ============================================================================
-- 城脉·智枢 关键事务 / 并发控制 / 幂等 演示 v1
--
-- ⚠️ 本脚本会【修改数据】（关闭冲突、写入审批、改状态）。
--    演示结束后想恢复初始状态：重新执行 02_mock_data.sql 即可。
--
-- 演示要点（对应申报 7.2）：
--   ① 审批事务：行锁(FOR UPDATE) + 阻断检查 + 原子写入 + 审计，失败回滚
--   ② 乐观锁：用 updated_at 作并发令牌，防止"读-改-写"互相覆盖
--   ③ 幂等：用唯一约束(project_no) + ON CONFLICT 防重复提交
-- ============================================================================

-- ============================================================================
-- ① 审批事务 —— 失败路径：项目 501 存在未关闭冲突 → 抛异常回滚
-- ============================================================================
DO $$
DECLARE
    v_project_no     TEXT;
    v_open_conflicts INT;
BEGIN
    -- 行锁：锁定项目行，审批期间禁止并发修改
    SELECT project_no INTO v_project_no
    FROM project WHERE project_id = 501 FOR UPDATE;

    -- 重新核对：未关闭的阻断冲突（open/processing）
    SELECT count(*) INTO v_open_conflicts
    FROM project_conflict
    WHERE project_id = 501 AND status IN ('open','processing');

    IF v_open_conflicts > 0 THEN
        RAISE EXCEPTION '❌ 审批阻断：项目 % 存在 % 个未关闭冲突，事务回滚，未写入任何记录',
            v_project_no, v_open_conflicts;
    END IF;

    RAISE NOTICE '（不应到达：冲突检查已通过）';
END $$;

-- 验证：失败路径未新增任何审批记录（仍是 mock 里的 1 条）
SELECT '审批记录数(应为1)' AS check_item, count(*) AS result
FROM permit_approval WHERE project_id = 501;

-- ============================================================================
-- 准备：模拟协同处置完成 —— 关闭 501 的所有冲突
-- ============================================================================
UPDATE project_conflict
SET status = 'resolved'
WHERE project_id = 501 AND status IN ('open','processing');

-- ============================================================================
-- ① 审批事务 —— 成功路径：冲突已关闭，管线审核通过 → 原子提交
-- ============================================================================
DO $$
DECLARE
    v_project_no      TEXT;
    v_open_conflicts  INT;
    v_approved_review INT;
BEGIN
    SELECT project_no INTO v_project_no
    FROM project WHERE project_id = 501 FOR UPDATE;

    SELECT count(*) INTO v_open_conflicts
    FROM project_conflict
    WHERE project_id = 501 AND status IN ('open','processing');

    IF v_open_conflicts > 0 THEN
        RAISE EXCEPTION '审批阻断：存在 % 个未关闭冲突', v_open_conflicts;
    END IF;

    -- 必要审核：当前版本(approved)的管线审核至少 1 条
    SELECT count(*) INTO v_approved_review
    FROM pipeline_review pr
    JOIN pipeline_review_version prv ON prv.review_id = pr.review_id AND prv.is_current
    WHERE pr.project_pipeline_id IN (SELECT project_pipeline_id FROM project_pipeline WHERE project_id = 501)
      AND prv.conclusion = 'approved';

    IF v_approved_review < 1 THEN
        RAISE EXCEPTION '审批阻断：缺少通过的管线审核';
    END IF;

    -- 切换"当前有效审批"：旧审批置为非当前（部分唯一索引保证每项目至多一条当前审批）
    UPDATE permit_approval SET is_current = FALSE
    WHERE project_id = 501 AND is_current;

    -- 写入新审批（轮次自增）
    INSERT INTO permit_approval
        (project_id, approver_id, approval_round, approval_result, approval_basis, is_current)
    SELECT 501, 13, COALESCE(max(approval_round),0)+1, 'approved',
           '冲突已全部关闭且管线审核通过', TRUE
    FROM permit_approval WHERE project_id = 501;

    -- 审批依据：绑定到"当前通过的审核版本"（不指向会变的当前状态）
    INSERT INTO approval_review (approval_id, review_version_id)
    SELECT pa.approval_id, prv.review_version_id
    FROM permit_approval pa
    JOIN pipeline_review_version prv ON prv.is_current AND prv.conclusion = 'approved'
    WHERE pa.project_id = 501 AND pa.is_current;

    -- 更新项目状态
    UPDATE project SET status = 'approved', updated_at = now()
    WHERE project_id = 501;

    -- 审计
    INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data)
    VALUES (13, 'APPROVE', 'project', '501', '{"status":"approved"}');

    RAISE NOTICE '✅ 项目 % 审批通过，事务已原子提交', v_project_no;
END $$;

-- 验证成功路径的三处写入
SELECT project_id, approval_round, approval_result, is_current
FROM permit_approval WHERE project_id = 501 ORDER BY approval_round;

SELECT project_id, status FROM project WHERE project_id = 501;

SELECT operation_type, target_table, target_id, after_data
FROM audit_log WHERE operation_type = 'APPROVE' AND target_id = '501';

-- ============================================================================
-- ② 乐观锁：updated_at 作为并发令牌（\gset 是 psql 元命令，用 psql -f 跑）
-- ============================================================================
-- 会话A 读出当前令牌
SELECT updated_at AS t0 FROM project WHERE project_id = 502 \gset

-- 模拟会话B 在此期间抢先修改（updated_at 变了）
UPDATE project SET location_desc = '（并发会话B已修改）', updated_at = now()
WHERE project_id = 502;

-- 会话A 用旧令牌提交 → 0 行受影响 = 检测到并发冲突，需重读重试
UPDATE project SET location_desc = '会话A的修改', updated_at = now()
WHERE project_id = 502 AND updated_at = :'t0';

-- ============================================================================
-- ③ 幂等：唯一约束(project_no) + ON CONFLICT DO NOTHING 防重复提交
--    连跑两次：第一次插入成功，第二次 0 行（不产生重复）
-- ============================================================================
INSERT INTO project (project_no, project_name, applicant_unit_id, applicant_user_id,
                     project_type, location_desc, planned_start, planned_end)
VALUES ('P-2026-999', '幂等测试工程', 1, 10, '维修', '幂等演示',
        '2026-12-01 08:00:00+08', '2026-12-03 18:00:00+08')
ON CONFLICT (project_no) DO NOTHING
RETURNING project_id;
