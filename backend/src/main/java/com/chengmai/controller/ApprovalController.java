package com.chengmai.controller;

import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

/**
 * 许可审批：一个事务内 —— 行锁 → 阻断检查 → 切换当前审批 → 写入审批 → 更新状态 → 审计。
 * 对应 sql/05_transactions.sql 的审批事务，失败时抛异常自动回滚。
 */
@RestController
@RequestMapping("/api/approval")
public class ApprovalController {

    private final JdbcTemplate jdbc;

    public ApprovalController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @PostMapping("/{projectId}")
    @Transactional
    public ResponseEntity<?> approve(@PathVariable Long projectId, Authentication auth) {
        // 当前审批人的 user_id
        Long approverId = jdbc.queryForObject(
                "SELECT user_id FROM sys_user WHERE username = ?", Long.class, auth.getName());

        // 1) 行锁：锁定项目行，防止审批期间并发修改
        jdbc.queryForObject("SELECT project_no FROM project WHERE project_id = ? FOR UPDATE",
                String.class, projectId);

        // 2) 阻断检查：未关闭冲突
        Integer openConflicts = jdbc.queryForObject(
                "SELECT count(*) FROM project_conflict WHERE project_id = ? AND status IN ('open','processing')",
                Integer.class, projectId);
        if (openConflicts > 0) {
            return ResponseEntity.badRequest().body(
                    Map.of("error", "存在 " + openConflicts + " 个未关闭冲突，不能审批"));
        }

        // 3) 必要审核：当前版本(approved)的管线审核至少 1 条
        Integer approvedReviews = jdbc.queryForObject(
                "SELECT count(*) FROM pipeline_review pr " +
                "JOIN pipeline_review_version prv ON prv.review_id = pr.review_id AND prv.is_current " +
                "WHERE pr.project_pipeline_id IN (SELECT project_pipeline_id FROM project_pipeline WHERE project_id = ?) " +
                "  AND prv.conclusion = 'approved'",
                Integer.class, projectId);
        if (approvedReviews < 1) {
            return ResponseEntity.badRequest().body(Map.of("error", "缺少通过的管线审核"));
        }

        // 4) 切换当前有效审批（部分唯一索引保证每项目至多一条 is_current）
        jdbc.update("UPDATE permit_approval SET is_current = FALSE WHERE project_id = ? AND is_current", projectId);

        // 5) 写入新审批（轮次自增）
        jdbc.update(
                "INSERT INTO permit_approval (project_id, approver_id, approval_round, approval_result, approval_basis, is_current) " +
                "SELECT ?, ?, COALESCE(max(approval_round),0)+1, 'approved', '冲突已关闭且审核通过', TRUE " +
                "FROM permit_approval WHERE project_id = ?",
                projectId, approverId, projectId);

        // 6) 更新状态 + 审计
        jdbc.update("UPDATE project SET status = 'approved', updated_at = now() WHERE project_id = ?", projectId);
        jdbc.update("INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data) " +
                "VALUES (?, 'APPROVE', 'project', ?, '{\"status\":\"approved\"}')",
                approverId, projectId.toString());

        return ResponseEntity.ok(Map.of("message", "审批通过"));
    }
}
