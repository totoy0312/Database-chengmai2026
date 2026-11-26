package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;
import java.util.Map;

/**
 * 操作日志
 */
@RestController
@RequestMapping("/api")
public class LogController {

    private final JdbcTemplate jdbc;

    public LogController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/logs")
    public List<Map<String, Object>> logs() {
        return jdbc.queryForList(
                "SELECT al.log_id, u.real_name AS operator, al.operation_type, al.target_table, al.target_id, al.operation_time, al.after_data " +
                "FROM audit_log al JOIN sys_user u ON u.user_id = al.operator_id " +
                "ORDER BY al.operation_time DESC LIMIT 50");
    }

    /** 规则配置（只读，展示规则版本与阈值） */
    @GetMapping("/rules")
    public List<Map<String, Object>> rules() {
        return jdbc.queryForList(
                "SELECT cr.rule_id, cr.rule_code, cr.rule_name, ct.type_name, " +
                "       rv.version_no, rv.threshold_value, rv.threshold_unit, rv.verification_status, rv.effective_at " +
                "FROM conflict_rule cr " +
                "JOIN conflict_type ct ON ct.type_id = cr.type_id " +
                "LEFT JOIN rule_version rv ON rv.rule_id = cr.rule_id " +
                "ORDER BY cr.rule_id, rv.version_no");
    }
}
