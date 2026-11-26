package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * 数据质量检查：数据库约束（schema 强制）+ 业务数据质量（查询报告，含待核实状态）
 */
@RestController
@RequestMapping("/api")
public class DataQualityController {

    private final JdbcTemplate jdbc;

    public DataQualityController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/data-quality")
    public Map<String, Object> dataQuality() {
        Map<String, Object> result = new LinkedHashMap<>();

        // 数据库约束（已由 schema 强制，统计数量）
        Map<String, Object> constraints = new LinkedHashMap<>();
        constraints.put("primaryKeys", cnt("SELECT count(*) FROM information_schema.table_constraints WHERE table_schema='public' AND constraint_type='PRIMARY KEY'"));
        constraints.put("foreignKeys", cnt("SELECT count(*) FROM information_schema.table_constraints WHERE table_schema='public' AND constraint_type='FOREIGN KEY'"));
        constraints.put("uniqueConstraints", cnt("SELECT count(*) FROM information_schema.table_constraints WHERE table_schema='public' AND constraint_type='UNIQUE'"));
        constraints.put("checkConstraints", cnt("SELECT count(*) FROM pg_constraint WHERE contype='c' AND connamespace='public'::regnamespace"));
        result.put("dbConstraints", constraints);

        // 业务数据质量检查（每项带 异常数 + 处理建议 + 样本）
        List<Map<String, Object>> checks = new ArrayList<>();
        checks.add(biz("管线埋深待核实", "埋深为空的管线（合法待核实状态，非非法数据）",
                "SELECT count(*) FROM pipeline WHERE depth_m IS NULL", "补充物探/竣工资料核实埋深", "低",
                "SELECT pipeline_code, pipeline_type FROM pipeline WHERE depth_m IS NULL LIMIT 3"));
        checks.add(biz("管线核实状态待核实", "verification_status=pending 的管线",
                "SELECT count(*) FROM pipeline WHERE verification_status='pending'", "权属单位补充核实", "低",
                "SELECT pipeline_code, pipeline_type FROM pipeline WHERE verification_status='pending' LIMIT 3"));
        checks.add(biz("长期未处理冲突", "open/processing 超过 30 天的冲突",
                "SELECT count(*) FROM project_conflict WHERE status IN ('open','processing') AND detected_at < now() - interval '30 days'", "督办相关单位限期处理", "高",
                "SELECT conflict_id, type_id, status FROM project_conflict WHERE status IN ('open','processing') AND detected_at < now() - interval '30 days' LIMIT 3"));
        checks.add(biz("项目缺少施工区域", "没有 work_zone 的工程",
                "SELECT count(*) FROM project p WHERE NOT EXISTS (SELECT 1 FROM work_zone w WHERE w.project_id=p.project_id)", "补充施工区域空间数据", "中",
                "SELECT project_no, project_name FROM project p WHERE NOT EXISTS (SELECT 1 FROM work_zone w WHERE w.project_id=p.project_id) LIMIT 3"));
        checks.add(biz("项目缺少关联管线", "没有 project_pipeline 关联的工程",
                "SELECT count(*) FROM project p WHERE NOT EXISTS (SELECT 1 FROM project_pipeline pp WHERE pp.project_id=p.project_id)", "补充涉及管线关联", "中",
                "SELECT project_no, project_name FROM project p WHERE NOT EXISTS (SELECT 1 FROM project_pipeline pp WHERE pp.project_id=p.project_id) LIMIT 3"));
        result.put("businessChecks", checks);
        return result;
    }

    private Map<String, Object> biz(String name, String desc, String countSql, String suggestion, String severity, String sampleSql) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("name", name);
        m.put("description", desc);
        m.put("abnormal", cnt(countSql));
        m.put("suggestion", suggestion);
        m.put("severity", severity);
        m.put("samples", jdbc.queryForList(sampleSql));
        return m;
    }

    private Integer cnt(String sql) {
        return jdbc.queryForObject(sql, Integer.class);
    }
}
