package com.chengmai.controller;

import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/projects")
public class ProjectController {

    private final JdbcTemplate jdbc;

    public ProjectController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** 工程列表（数据级权限：施工单位只能看本单位的工程） */
    @GetMapping
    public List<Map<String, Object>> list(Authentication auth) {
        String role = roleOf(auth.getName());
        String base = "SELECT p.project_id, p.project_no, p.project_name, p.project_type, " +
                "p.status, p.planned_start, p.planned_end, u.unit_name AS applicant_unit, " +
                "(SELECT count(*) FROM project_conflict pc WHERE pc.project_id = p.project_id AND pc.status IN ('open','processing')) AS risk_count " +
                "FROM project p JOIN owner_unit u ON u.unit_id = p.applicant_unit_id ";
        if ("CONSTRUCTION".equals(role)) {
            return jdbc.queryForList(base +
                    "WHERE p.applicant_unit_id = (SELECT org_id FROM sys_user WHERE username = ?) ORDER BY p.project_id",
                    auth.getName());
        }
        return jdbc.queryForList(base + "ORDER BY p.project_id");
    }

    /** 高级查询：多条件组合 + 分页 + 数据权限（EXISTS 子查询，查询在后端执行） */
    @GetMapping("/search")
    public Map<String, Object> search(
            @RequestParam(required = false) String name,
            @RequestParam(required = false) String applicantUnit,
            @RequestParam(required = false) String status,
            @RequestParam(required = false) String startFrom,
            @RequestParam(required = false) String startTo,
            @RequestParam(required = false) String pipelineType,
            @RequestParam(required = false) String conflictType,
            @RequestParam(required = false) String approvalStatus,
            @RequestParam(defaultValue = "1") int page,
            @RequestParam(defaultValue = "10") int size,
            Authentication auth) {

        String role = roleOf(auth.getName());
        List<String> conds = new ArrayList<>();
        List<Object> params = new ArrayList<>();
        StringBuilder from = new StringBuilder(
                "FROM project p JOIN owner_unit u ON u.unit_id = p.applicant_unit_id ");

        // 数据权限
        if ("CONSTRUCTION".equals(role)) {
            conds.add("p.applicant_unit_id = (SELECT org_id FROM sys_user WHERE username = ?)");
            params.add(auth.getName());
        } else if ("PIPELINE_OWNER".equals(role)) {
            from.append("JOIN project_pipeline pp ON pp.project_id = p.project_id " +
                       "JOIN pipeline pl ON pl.pipeline_id = pp.pipeline_id ");
            conds.add("pl.owner_unit_id = (SELECT org_id FROM sys_user WHERE username = ?)");
            params.add(auth.getName());
        }

        // 组合条件
        if (name != null && !name.isBlank()) { conds.add("p.project_name ILIKE ?"); params.add("%" + name + "%"); }
        if (applicantUnit != null && !applicantUnit.isBlank()) { conds.add("u.unit_name ILIKE ?"); params.add("%" + applicantUnit + "%"); }
        if (status != null && !status.isBlank()) { conds.add("p.status = ?"); params.add(status); }
        if (startFrom != null && !startFrom.isBlank()) { conds.add("p.planned_end >= ?::timestamptz"); params.add(startFrom); }
        if (startTo != null && !startTo.isBlank()) { conds.add("p.planned_start <= ?::timestamptz"); params.add(startTo); }
        if (pipelineType != null && !pipelineType.isBlank()) {
            conds.add("EXISTS (SELECT 1 FROM project_pipeline pp2 JOIN pipeline pl2 ON pl2.pipeline_id = pp2.pipeline_id WHERE pp2.project_id = p.project_id AND pl2.pipeline_type = ?)");
            params.add(pipelineType);
        }
        if (conflictType != null && !conflictType.isBlank()) {
            conds.add("EXISTS (SELECT 1 FROM project_conflict pc2 JOIN conflict_type ct2 ON ct2.type_id = pc2.type_id WHERE pc2.project_id = p.project_id AND ct2.type_code = ?)");
            params.add(conflictType);
        }
        if (approvalStatus != null && !approvalStatus.isBlank()) {
            conds.add("EXISTS (SELECT 1 FROM permit_approval pa2 WHERE pa2.project_id = p.project_id AND pa2.approval_result = ?)");
            params.add(approvalStatus);
        }

        String where = conds.isEmpty() ? "" : " WHERE " + String.join(" AND ", conds);

        List<Object> listParams = new ArrayList<>(params);
        listParams.add(size);
        listParams.add((page - 1) * size);
        List<Map<String, Object>> list = jdbc.queryForList(
                "SELECT DISTINCT p.project_id, p.project_no, p.project_name, p.project_type, p.status, " +
                "p.planned_start, p.planned_end, u.unit_name AS applicant_unit, " +
                "(SELECT count(*) FROM project_conflict pc WHERE pc.project_id = p.project_id AND pc.status IN ('open','processing')) AS risk_count " +
                from + where + " ORDER BY p.project_id LIMIT ? OFFSET ?", listParams.toArray());

        Integer total = jdbc.queryForObject(
                "SELECT count(DISTINCT p.project_id) " + from + where, Integer.class, params.toArray());

        Map<String, Object> result = new LinkedHashMap<>();
        result.put("list", list);
        result.put("page", page);
        result.put("size", size);
        result.put("total", total);
        return result;
    }

    /** 工程详情 */
    @GetMapping("/{id}")
    public Map<String, Object> detail(@PathVariable Long id) {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("project", jdbc.queryForMap(
                "SELECT p.project_id, p.project_no, p.project_name, p.project_type, p.location_desc, " +
                "       p.status, p.planned_start, p.planned_end, u.unit_name AS applicant_unit " +
                "FROM project p JOIN owner_unit u ON u.unit_id = p.applicant_unit_id WHERE p.project_id = ?", id));
        result.put("workZones", jdbc.queryForList(
                "SELECT work_zone_id, zone_name, work_type, ST_AsGeoJSON(work_geom) AS geojson FROM work_zone WHERE project_id = ?", id));
        result.put("pipelines", jdbc.queryForList(
                "SELECT pl.pipeline_id, pl.pipeline_code, pl.pipeline_type, pl.depth_m, pl.diameter_mm, pl.verification_status, u.unit_name AS owner_unit " +
                "FROM project_pipeline pp JOIN pipeline pl ON pl.pipeline_id = pp.pipeline_id " +
                "JOIN owner_unit u ON u.unit_id = pl.owner_unit_id WHERE pp.project_id = ?", id));
        result.put("conflicts", jdbc.queryForList(
                "SELECT pc.conflict_id, pc.status, pc.detected_at, ct.type_code, ct.type_name " +
                "FROM project_conflict pc JOIN conflict_type ct ON ct.type_id = pc.type_id WHERE pc.project_id = ? ORDER BY pc.conflict_id", id));
        result.put("reviews", jdbc.queryForList(
                "SELECT pr.review_id, pr.status, u.unit_name AS review_unit, prv.review_round, prv.conclusion, prv.opinion, prv.submitted_at " +
                "FROM project_pipeline pp JOIN pipeline_review pr ON pr.project_pipeline_id = pp.project_pipeline_id " +
                "JOIN owner_unit u ON u.unit_id = pr.review_unit_id " +
                "LEFT JOIN pipeline_review_version prv ON prv.review_id = pr.review_id AND prv.is_current WHERE pp.project_id = ?", id));
        result.put("approvals", jdbc.queryForList(
                "SELECT approval_id, approval_round, approval_result, approval_basis, approved_at, is_current FROM permit_approval WHERE project_id = ? ORDER BY approval_round", id));
        result.put("restoration", jdbc.queryForList(
                "SELECT restoration_id, restore_desc, accept_conclusion, defect_rectify, recheck_result, accepted_at FROM road_restoration WHERE project_id = ?", id));
        result.put("planChanges", jdbc.queryForList(
                "SELECT change_id, original_start, original_end, new_start, new_end, reason, changed_at, recheck_needed " +
                "FROM plan_change WHERE project_id = ? ORDER BY change_id DESC", id));
        return result;
    }

    /** 项目进度时间轴 */
    @GetMapping("/{id}/timeline")
    public List<Map<String, Object>> timeline(@PathVariable Long id) {
        String status = jdbc.queryForObject("SELECT status FROM project WHERE project_id = ?", String.class, id);
        Integer conflicts = jdbc.queryForObject("SELECT count(*) FROM project_conflict WHERE project_id = ?", Integer.class, id);
        Integer reviews = jdbc.queryForObject("SELECT count(*) FROM pipeline_review WHERE project_pipeline_id IN (SELECT project_pipeline_id FROM project_pipeline WHERE project_id = ?)", Integer.class, id);
        Integer approvals = jdbc.queryForObject("SELECT count(*) FROM permit_approval WHERE project_id = ?", Integer.class, id);
        Integer restorations = jdbc.queryForObject("SELECT count(*) FROM road_restoration WHERE project_id = ?", Integer.class, id);

        List<Map<String, Object>> stages = new ArrayList<>();
        stages.add(stage(1, "项目申报", "施工单位提交项目申请", !"draft".equals(status)));
        stages.add(stage(2, "冲突识别", "系统完成初步风险筛查", conflicts > 0));
        stages.add(stage(3, "权属单位审核", "相关单位提交审核意见", reviews > 0));
        stages.add(stage(4, "道路管理部门审批", "审核施工方案", approvals > 0));
        stages.add(stage(5, "施工与道路恢复", "施工记录、完工申请和验收", restorations > 0 || "accepted".equals(status) || "completed".equals(status)));
        return stages;
    }

    /** 项目申报：创建工程 + 施工区 + 关联管线 */
    @PostMapping
    @Transactional
    public ResponseEntity<?> create(@RequestBody Map<String, Object> body, Authentication auth) {
        Long userId = userId(auth.getName());
        Long orgId = jdbc.queryForObject("SELECT org_id FROM sys_user WHERE user_id = ?", Long.class, userId);
        String projectNo = "P-" + System.currentTimeMillis();

        Long projectId = jdbc.queryForObject(
                "INSERT INTO project (project_no, project_name, applicant_unit_id, applicant_user_id, project_type, location_desc, planned_start, planned_end, status) " +
                "VALUES (?, ?, ?, ?, ?, ?, ?::timestamptz, ?::timestamptz, 'submitted') RETURNING project_id",
                Long.class,
                projectNo, body.get("project_name"), orgId, userId, body.get("project_type"),
                body.get("location_desc"), body.get("planned_start"), body.get("planned_end"));

        // 施工区域：以经纬度为中心生成约 300m 见方的面
        Double lng = Double.valueOf(String.valueOf(body.getOrDefault("lng", 106.56)));
        Double lat = Double.valueOf(String.valueOf(body.getOrDefault("lat", 29.55)));
        jdbc.update("INSERT INTO work_zone (project_id, zone_name, work_geom, work_type) VALUES (?, ?, ST_MakeEnvelope(?, ?, ?, ?, 4326), ?)",
                projectId, body.get("project_name") + "施工区", lng - 0.0015, lat - 0.0015, lng + 0.0015, lat + 0.0015, body.getOrDefault("work_type", "开挖"));

        // 关联管线
        List<?> pipelineIds = (List<?>) body.get("pipeline_ids");
        if (pipelineIds != null) {
            for (Object pid : pipelineIds) {
                jdbc.update("INSERT INTO project_pipeline (project_id, pipeline_id, relation_status, check_status) VALUES (?, ?, 'related', 'pending')",
                        projectId, Long.valueOf(String.valueOf(pid)));
            }
        }
        jdbc.update("INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data) VALUES (?, 'INSERT', 'project', ?, ?::jsonb)",
                userId, projectId.toString(), "{\"project_no\":\"" + projectNo + "\"}");

        return ResponseEntity.ok(Map.of("project_id", projectId, "project_no", projectNo, "message", "申报成功"));
    }

    /** 提交完工申请 */
    @PostMapping("/{id}/restoration")
    @Transactional
    public ResponseEntity<?> submitRestoration(@PathVariable Long id, @RequestBody Map<String, Object> body, Authentication auth) {
        Long userId = userId(auth.getName());
        jdbc.update("INSERT INTO road_restoration (project_id, restore_desc) VALUES (?, ?)",
                id, body.getOrDefault("restore_desc", "路面恢复完毕"));
        jdbc.update("UPDATE project SET status = 'completed', updated_at = now() WHERE project_id = ?", id);
        jdbc.update("INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data) VALUES (?, 'UPDATE', 'project', ?, ?::jsonb)",
                userId, id.toString(), "{\"status\":\"completed\"}");
        return ResponseEntity.ok(Map.of("message", "完工申请已提交"));
    }

    /** 验收 */
    @PostMapping("/{id}/accept")
    @Transactional
    public ResponseEntity<?> accept(@PathVariable Long id, @RequestBody Map<String, Object> body, Authentication auth) {
        Long userId = userId(auth.getName());
        String conclusion = String.valueOf(body.getOrDefault("accept_conclusion", "passed"));
        jdbc.update("UPDATE road_restoration SET accepted_by = ?, accept_conclusion = ?, accepted_at = now() WHERE project_id = ? AND accepted_at IS NULL",
                userId, conclusion, id);
        if ("passed".equals(conclusion)) {
            jdbc.update("UPDATE project SET status = 'accepted', updated_at = now() WHERE project_id = ?", id);
        }
        jdbc.update("INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data) VALUES (?, 'UPDATE', 'project', ?, ?::jsonb)",
                userId, id.toString(), "{\"status\":\"" + (conclusion.equals("passed") ? "accepted" : "completed") + "\"}");
        return ResponseEntity.ok(Map.of("message", "验收完成"));
    }

    /** 施工计划变更：提交申请（status=pending），审核通过后才更新正式计划 */
    @PostMapping("/{id}/plan-change")
    @Transactional
    public ResponseEntity<?> planChange(@PathVariable Long id, @RequestBody Map<String, Object> body, Authentication auth) {
        Long userId = userId(auth.getName());
        Map<String, Object> p = jdbc.queryForMap("SELECT planned_start, planned_end FROM project WHERE project_id = ?", id);
        Long changeId = jdbc.queryForObject(
                "INSERT INTO plan_change (project_id, original_start, original_end, new_start, new_end, reason, changed_by) " +
                "VALUES (?, ?, ?, ?::timestamptz, ?::timestamptz, ?, ?) RETURNING change_id",
                Long.class,
                id, p.get("planned_start"), p.get("planned_end"),
                body.get("new_start"), body.get("new_end"), body.getOrDefault("reason", ""), userId);
        jdbc.update("INSERT INTO audit_log (operator_id, operation_type, target_table, target_id, after_data) VALUES (?, 'INSERT', 'plan_change', ?, ?::jsonb)",
                userId, changeId.toString(), "{\"status\":\"pending\"}");
        return ResponseEntity.ok(Map.of("change_id", changeId, "message", "变更申请已提交，待审核"));
    }

    private Map<String, Object> stage(int order, String name, String desc, boolean done) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("order", order);
        m.put("name", name);
        m.put("desc", desc);
        m.put("done", done);
        return m;
    }

    private Long userId(String username) {
        return jdbc.queryForObject("SELECT user_id FROM sys_user WHERE username = ?", Long.class, username);
    }

    private String roleOf(String username) {
        return jdbc.queryForObject(
                "SELECT r.role_code FROM sys_user_role ur JOIN sys_role r ON r.role_id = ur.role_id " +
                "WHERE ur.user_id = (SELECT user_id FROM sys_user WHERE username = ?) LIMIT 1", String.class, username);
    }
}
