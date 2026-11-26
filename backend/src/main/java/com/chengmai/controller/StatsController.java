package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 仪表盘统计
 */
@RestController
@RequestMapping("/api")
public class StatsController {

    private final JdbcTemplate jdbc;

    public StatsController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/stats")
    public Map<String, Object> stats() {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("totalProjects", count("SELECT count(*) FROM project"));
        m.put("underReview",   count("SELECT count(*) FROM project WHERE status = 'under_review'"));
        m.put("inConstruction",count("SELECT count(*) FROM project WHERE status IN ('approved','in_construction')"));
        m.put("accepted",      count("SELECT count(*) FROM project WHERE status = 'accepted'"));
        m.put("openConflicts", count("SELECT count(*) FROM project_conflict WHERE status IN ('open','processing')"));
        m.put("conflictsByType", jdbc.queryForList(
                "SELECT ct.type_code, ct.type_name, count(*) AS cnt " +
                "FROM project_conflict pc " +
                "JOIN conflict_type ct ON ct.type_id = pc.type_id " +
                "WHERE pc.status IN ('open','processing') " +
                "GROUP BY ct.type_code, ct.type_name " +
                "ORDER BY ct.type_code"));
        return m;
    }

    private Integer count(String sql) {
        return jdbc.queryForObject(sql, Integer.class);
    }
}
