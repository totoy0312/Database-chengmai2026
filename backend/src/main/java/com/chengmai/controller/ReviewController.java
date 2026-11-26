package com.chengmai.controller;

import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

/**
 * 协同审批：我的待办 + 提交管线权属审核
 */
@RestController
@RequestMapping("/api/reviews")
public class ReviewController {

    private final JdbcTemplate jdbc;

    public ReviewController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** 待办：管线单位看到待审的管线审核，审批部门看到待审批的工程 */
    @GetMapping("/todo")
    public Map<String, Object> todo(Authentication auth) {
        Long userId = userId(auth.getName());
        String role = roleOf(userId);

        Map<String, Object> m = new java.util.LinkedHashMap<>();
        if ("APPROVER".equals(role)) {
            m.put("pendingApprovals", jdbc.queryForList(
                    "SELECT p.project_id, p.project_no, p.project_name, p.status, p.planned_start, p.planned_end " +
                    "FROM project p WHERE p.status IN ('submitted','under_review') ORDER BY p.project_id"));
        } else {
            m.put("pendingApprovals", List.of());
        }

        // 管线审核待办：仅列出当前用户所属单位待审的记录（管线权属角色）
        List<Map<String, Object>> reviews = jdbc.queryForList(
                "SELECT pr.review_id, p.project_id, p.project_no, p.project_name, " +
                "       pl.pipeline_code, pl.pipeline_type, u.unit_name AS review_unit, pr.status " +
                "FROM pipeline_review pr " +
                "JOIN project_pipeline pp ON pp.project_pipeline_id = pr.project_pipeline_id " +
                "JOIN project p ON p.project_id = pp.project_id " +
                "JOIN pipeline pl ON pl.pipeline_id = pp.pipeline_id " +
                "JOIN owner_unit u ON u.unit_id = pr.review_unit_id " +
                "WHERE pr.status IN ('pending','supplement') " +
                "  AND pr.review_unit_id = (SELECT org_id FROM sys_user WHERE user_id = ?) " +
                "ORDER BY pr.review_id", userId);
        m.put("pipelineReviews", reviews);
        return m;
    }

    /** 提交审核：新增一条审核版本，更新审核状态，写审计日志（事务） */
    @PostMapping("/{reviewId}/submit")
    @Transactional
    public ResponseEntity<?> submit(@PathVariable Long reviewId,
                                    @RequestBody Map<String, String> body,
                                    Authentication auth) {
        Long userId = userId(auth.getName());
        String conclusion = body.getOrDefault("conclusion", "approved");
        String opinion = body.getOrDefault("opinion", "");

        // 兼容：conclusion 为中文时归一化
        String norm = switch (conclusion) {
            case "通过", "approved" -> "approved";
            case "修改", "supplement" -> "supplement";
            case "不通过", "rejected" -> "rejected";
            default -> conclusion;
        };

        // 旧当前版本置非当前
        jdbc.update("UPDATE pipeline_review_version SET is_current = FALSE WHERE review_id = ? AND is_current", reviewId);

        // 新版本轮次自增
        jdbc.update(
                "INSERT INTO pipeline_review_version (review_id, review_round, opinion, conclusion, submitted_by, is_current) " +
                "SELECT ?, COALESCE(max(review_round),0)+1, ?, ?, ?, TRUE FROM pipeline_review_version WHERE review_id = ?",
                reviewId, opinion, norm, userId, reviewId);

        // 更新审核总览状态
        jdbc.update("UPDATE pipeline_review SET status = ?, updated_at = now() WHERE review_id = ?", norm, reviewId);

        // 审计
        jdbc.update("INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data) " +
                "VALUES (?, 'REVIEW', 'pipeline_review', ?, ?::jsonb)",
                userId, reviewId.toString(), "{\"conclusion\":\"" + norm + "\"}");

        return ResponseEntity.ok(Map.of("message", "审核已提交"));
    }

    private Long userId(String username) {
        return jdbc.queryForObject("SELECT user_id FROM sys_user WHERE username = ?", Long.class, username);
    }

    private String roleOf(Long userId) {
        return jdbc.queryForObject(
                "SELECT r.role_code FROM sys_user_role ur JOIN sys_role r ON r.role_id = ur.role_id " +
                "WHERE ur.user_id = ? LIMIT 1", String.class, userId);
    }
}
