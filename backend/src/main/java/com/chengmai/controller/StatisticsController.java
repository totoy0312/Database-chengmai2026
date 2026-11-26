package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 数据分析：统计结果从数据库真实聚合，且执行与列表相同的数据权限控制。
 */
@RestController
@RequestMapping("/api")
public class StatisticsController {

    private final JdbcTemplate jdbc;

    public StatisticsController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/analysis")
    public Map<String, Object> analysis(Authentication auth) {
        String username = auth.getName();
        String role = roleOf(username);
        Object[] args = new Object[]{username};

        Map<String, Object> result = new LinkedHashMap<>();

        // 1) 项目状态分布（project 表，列 p.project_id）
        result.put("statusStats", jdbc.queryForList(
                "SELECT status, count(*) AS cnt FROM project p WHERE 1=1" + scope("p.project_id", role) + " GROUP BY status ORDER BY status", args));

        // 2) 冲突类型分布（project_conflict 表，列 pc.project_id）
        result.put("conflictTypeStats", jdbc.queryForList(
                "SELECT ct.type_code, ct.type_name, count(pc.conflict_id) AS cnt " +
                "FROM project_conflict pc JOIN conflict_type ct ON ct.type_id = pc.type_id " +
                "WHERE pc.status IN ('open','processing')" + scope("pc.project_id", role) + " GROUP BY ct.type_code, ct.type_name ORDER BY ct.type_code", args));

        // 3) 各权属单位风险（approver 看全部；管线权属单位只看本单位）
        if ("PIPELINE_OWNER".equals(role)) {
            result.put("unitRiskStats", jdbc.queryForList(
                    "SELECT u.unit_name, count(pc.conflict_id) AS open_risk_cnt " +
                    "FROM owner_unit u LEFT JOIN pipeline p ON p.owner_unit_id = u.unit_id " +
                    "LEFT JOIN project_conflict pc ON pc.related_object_type='pipeline' AND pc.related_object_id=p.pipeline_id AND pc.status IN ('open','processing') " +
                    "WHERE u.unit_id = (SELECT org_id FROM sys_user WHERE username = ?) GROUP BY u.unit_name", username));
        } else {
            result.put("unitRiskStats", jdbc.queryForList(
                    "SELECT u.unit_name, count(pc.conflict_id) AS open_risk_cnt " +
                    "FROM owner_unit u LEFT JOIN pipeline p ON p.owner_unit_id = u.unit_id " +
                    "LEFT JOIN project_conflict pc ON pc.related_object_type='pipeline' AND pc.related_object_id=p.pipeline_id AND pc.status IN ('open','processing') " +
                    "WHERE u.org_category='pipeline_owner' GROUP BY u.unit_name ORDER BY u.unit_name"));
        }

        // 4) 每月新增项目（project 表，列 p.created_at）
        result.put("monthlyProjects", jdbc.queryForList(
                "SELECT to_char(p.created_at,'YYYY-MM') AS month, count(*) AS cnt FROM project p WHERE 1=1" + scope("p.project_id", role) + " GROUP BY month ORDER BY month", args));

        // 5) 审批统计（permit_approval 表，列 pa.project_id，避免与 project.project_id 歧义）
        result.put("approvalStats", jdbc.queryForList(
                "SELECT count(*) AS total, count(*) FILTER (WHERE approval_result='approved') AS approved, " +
                "CASE WHEN count(*)>0 THEN round(100.0*count(*) FILTER (WHERE approval_result='approved')/count(*),1) ELSE 0 END AS rate, " +
                "round(avg(EXTRACT(EPOCH FROM (pa.approved_at - p.created_at))) FILTER (WHERE pa.approval_result='approved'),0) AS avg_seconds " +
                "FROM permit_approval pa JOIN project p ON p.project_id=pa.project_id WHERE 1=1" + scope("pa.project_id", role), args));
        return result;
    }

    /** 数据权限范围：按角色返回限定某 project_id 列的 WHERE 片段（approver 返回空串=看全部） */
    private String scope(String col, String role) {
        if ("CONSTRUCTION".equals(role)) {
            return " AND " + col + " IN (SELECT project_id FROM project WHERE applicant_unit_id = (SELECT org_id FROM sys_user WHERE username = ?))";
        } else if ("PIPELINE_OWNER".equals(role)) {
            return " AND " + col + " IN (SELECT pp.project_id FROM project_pipeline pp JOIN pipeline pl ON pl.pipeline_id = pp.pipeline_id WHERE pl.owner_unit_id = (SELECT org_id FROM sys_user WHERE username = ?))";
        }
        return "";
    }

    private String roleOf(String username) {
        return jdbc.queryForObject(
                "SELECT r.role_code FROM sys_user_role ur JOIN sys_role r ON r.role_id = ur.role_id " +
                "WHERE ur.user_id = (SELECT user_id FROM sys_user WHERE username = ?) LIMIT 1", String.class, username);
    }
}
