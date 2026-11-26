package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 全局搜索：项目 / 管线 / 道路 / 冲突
 */
@RestController
@RequestMapping("/api")
public class SearchController {

    private final JdbcTemplate jdbc;

    public SearchController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/search")
    public Map<String, Object> search(@RequestParam String q) {
        String kw = "%" + q + "%";
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("projects", jdbc.queryForList(
                "SELECT project_id, project_no, project_name, status FROM project " +
                "WHERE project_name ILIKE ? OR project_no ILIKE ? LIMIT 10", kw, kw));
        m.put("pipelines", jdbc.queryForList(
                "SELECT pipeline_id, pipeline_code, pipeline_type FROM pipeline " +
                "WHERE pipeline_code ILIKE ? OR pipeline_type ILIKE ? LIMIT 10", kw, kw));
        m.put("roads", jdbc.queryForList(
                "SELECT segment_id, road_name, road_grade FROM road_segment WHERE road_name ILIKE ? LIMIT 10", kw));
        m.put("conflicts", jdbc.queryForList(
                "SELECT pc.conflict_id, p.project_name, ct.type_name, pc.status " +
                "FROM project_conflict pc " +
                "JOIN project p ON p.project_id = pc.project_id " +
                "JOIN conflict_type ct ON ct.type_id = pc.type_id " +
                "WHERE p.project_name ILIKE ? OR ct.type_name ILIKE ? LIMIT 10", kw, kw));
        return m;
    }
}
