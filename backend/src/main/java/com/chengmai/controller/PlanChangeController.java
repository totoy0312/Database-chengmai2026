package com.chengmai.controller;

import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

/**
 * 施工计划变更审核：变更通过审核后才更新正式计划。
 * 用行锁(FOR UPDATE) + 条件更新(status='pending') 防止并发/重复审核。
 */
@RestController
@RequestMapping("/api/plan-changes")
public class PlanChangeController {

    private final JdbcTemplate jdbc;

    public PlanChangeController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** 待审核的变更 */
    @GetMapping("/todo")
    public List<Map<String, Object>> todo() {
        return jdbc.queryForList(
                "SELECT pc.change_id, pc.project_id, p.project_name, pc.original_start, pc.original_end, " +
                "       pc.new_start, pc.new_end, pc.reason, pc.changed_at, pc.status, u.real_name AS applicant " +
                "FROM plan_change pc " +
                "JOIN project p ON p.project_id = pc.project_id " +
                "LEFT JOIN sys_user u ON u.user_id = pc.changed_by " +
                "WHERE pc.status = 'pending' ORDER BY pc.change_id");
    }

    /** 审核变更：approved 才更新正式计划；同事务 + 行锁 + 条件更新 */
    @PostMapping("/{id}/review")
    @Transactional
    public ResponseEntity<?> review(@PathVariable Long id, @RequestBody Map<String, Object> body, Authentication auth) {
        Long userId = userId(auth.getName());
        String conclusion = normalize(String.valueOf(body.getOrDefault("conclusion", "approved")));
        String opinion = (String) body.getOrDefault("opinion", "");

        // 1) 行锁：锁定变更记录，防并发审核
        Map<String, Object> change = jdbc.queryForMap(
                "SELECT * FROM plan_change WHERE change_id = ? FOR UPDATE", id);

        // 2) 条件检查：只有 pending 可审，防止重复审核
        if (!"pending".equals(change.get("status"))) {
            return ResponseEntity.badRequest().body(Map.of("error", "该变更已审核，当前状态：" + change.get("status")));
        }

        // 3) 旧当前审核置非当前
        jdbc.update("UPDATE plan_change_review SET is_current = FALSE WHERE change_id = ? AND is_current", id);

        // 4) 插入新审核（轮次自增）
        jdbc.update(
                "INSERT INTO plan_change_review (change_id, review_round, reviewer_id, review_result, opinion, is_current) " +
                "SELECT ?, COALESCE(max(review_round),0)+1, ?, ?, ?, TRUE FROM plan_change_review WHERE change_id = ?",
                id, userId, conclusion, opinion, id);

        // 5) 更新变更状态
        String newStatus = "approved".equals(conclusion) ? "approved"
                : "rejected".equals(conclusion) ? "rejected" : "pending";
        jdbc.update("UPDATE plan_change SET status = ? WHERE change_id = ?", newStatus, id);

        // 6) 仅审核通过才更新正式计划（同一事务，原子）
        if ("approved".equals(conclusion)) {
            jdbc.update("UPDATE project SET planned_start = ?, planned_end = ?, updated_at = now() WHERE project_id = ?",
                    change.get("new_start"), change.get("new_end"), change.get("project_id"));
        }

        // 7) 审计
        jdbc.update("INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data) " +
                "VALUES (?, 'REVIEW', 'plan_change', ?, ?::jsonb)",
                userId, id.toString(), "{\"conclusion\":\"" + conclusion + "\"}");

        return ResponseEntity.ok(Map.of("message", "审核完成：" + conclusion,
                "plan_updated", "approved".equals(conclusion)));
    }

    private String normalize(String c) {
        return switch (c) {
            case "通过", "approved" -> "approved";
            case "不通过", "rejected" -> "rejected";
            case "修改", "supplement" -> "supplement";
            default -> c;
        };
    }

    private Long userId(String username) {
        return jdbc.queryForObject("SELECT user_id FROM sys_user WHERE username = ?", Long.class, username);
    }
}
