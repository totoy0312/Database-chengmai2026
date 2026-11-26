package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 工作台：数据统计 / 风险统计 / 待办 / 项目动态 / 风险趋势
 */
@RestController
@RequestMapping("/api")
public class DashboardController {

    private final JdbcTemplate jdbc;

    public DashboardController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/dashboard")
    public Map<String, Object> dashboard() {
        Map<String, Object> m = new LinkedHashMap<>();

        // 1) 数据统计
        Map<String, Object> dataStats = new LinkedHashMap<>();
        dataStats.put("totalProjects", cnt("SELECT count(*) FROM project"));
        dataStats.put("inConstruction", cnt("SELECT count(*) FROM project WHERE status IN ('approved','in_construction')"));
        dataStats.put("pendingApproval", cnt("SELECT count(*) FROM project WHERE status IN ('submitted','under_review')"));
        dataStats.put("pendingConflicts", cnt("SELECT count(*) FROM project_conflict WHERE status IN ('open','processing')"));
        m.put("dataStats", dataStats);

        // 2) 风险统计（按冲突大类）
        Map<String, Object> riskStats = new LinkedHashMap<>();
        riskStats.put("pipeline", cntConflict("('C1','C2')"));   // 管线冲突
        riskStats.put("project",  cntConflict("('C3','C6')"));   // 项目冲突
        riskStats.put("traffic",  cntConflict("('C4')"));        // 交通影响
        riskStats.put("sensitive", cntConflict("('C5')"));       // 敏感场所
        m.put("riskStats", riskStats);

        // 3) 待办事项
        Map<String, Object> todos = new LinkedHashMap<>();
        todos.put("pendingReview", cnt("SELECT count(*) FROM project WHERE status IN ('submitted','under_review')"));
        todos.put("pendingConflicts", cnt("SELECT count(*) FROM project_conflict WHERE status IN ('open','processing')"));
        todos.put("pendingAcceptance", cnt("SELECT count(*) FROM project WHERE status = 'completed'"));
        m.put("todos", todos);

        // 4) 项目动态：最近工程 + 最近操作
        m.put("recentProjects", jdbc.queryForList(
                "SELECT project_id, project_no, project_name, status, updated_at " +
                "FROM project ORDER BY updated_at DESC LIMIT 5"));
        m.put("recentActivities", jdbc.queryForList(
                "SELECT al.operator_id, u.real_name AS operator, al.operation_type, al.target_table, al.target_id, al.operation_time " +
                "FROM audit_log al JOIN sys_user u ON u.user_id = al.operator_id " +
                "ORDER BY al.operation_time DESC LIMIT 6"));

        // 5) 风险趋势：近 30 天冲突数量变化
        m.put("conflictTrend", jdbc.queryForList(
                "SELECT to_char(detected_at, 'MM-DD') AS day, count(*) AS cnt " +
                "FROM project_conflict " +
                "WHERE detected_at >= now() - interval '30 days' " +
                "GROUP BY day, detected_at::date ORDER BY detected_at::date"));

        return m;
    }

    private Integer cnt(String sql) {
        return jdbc.queryForObject(sql, Integer.class);
    }

    private Integer cntConflict(String typeCodes) {
        return jdbc.queryForObject(
                "SELECT count(*) FROM project_conflict pc " +
                "JOIN conflict_type ct ON ct.type_id = pc.type_id " +
                "WHERE ct.type_code IN " + typeCodes + " AND pc.status IN ('open','processing')",
                Integer.class);
    }
}
