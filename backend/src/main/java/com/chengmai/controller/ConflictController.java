package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * 六类冲突【真实检测】：用 PostGIS 从几何/时间数据现场计算，
 * 与 sql/04_queries.sql 对应，阈值由 rule_version 动态取。
 */
@RestController
@RequestMapping("/api/conflicts")
public class ConflictController {

    private final JdbcTemplate jdbc;

    public ConflictController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    private static final String C1 = """
            SELECT p.project_no, w.zone_name, pl.pipeline_code, pl.pipeline_type
            FROM work_zone w
            JOIN project p ON p.project_id = w.project_id
            JOIN pipeline pl ON ST_Intersects(w.work_geom, pl.pipeline_geom)
            WHERE p.project_id = ? ORDER BY pl.pipeline_code""";

    private static final String C2 = """
            WITH effective_rule AS (
              SELECT rv.threshold_value, rv.version_no
              FROM rule_version rv JOIN conflict_rule cr ON cr.rule_id = rv.rule_id
              WHERE cr.rule_code = 'R-C2' AND rv.verification_status='verified'
                AND rv.effective_at <= now() AND (rv.expires_at IS NULL OR rv.expires_at > now())
              ORDER BY rv.version_no DESC LIMIT 1
            )
            SELECT pl.pipeline_code, pl.pipeline_type,
                   ROUND(ST_Distance(w.work_geom::geography, pl.pipeline_geom::geography)) AS dist_m,
                   er.threshold_value AS threshold_m, er.version_no AS rule_version
            FROM work_zone w
            JOIN project p ON p.project_id = w.project_id
            JOIN pipeline pl ON NOT ST_Intersects(w.work_geom, pl.pipeline_geom)
                   AND ST_DWithin(w.work_geom::geography, pl.pipeline_geom::geography,
                                  (SELECT threshold_value FROM effective_rule))
            CROSS JOIN effective_rule er
            WHERE p.project_id = ?""";

    private static final String C3 = """
            SELECT a.project_no AS proj_a, b.project_no AS proj_b,
                   wa.zone_name AS zone_a, wb.zone_name AS zone_b
            FROM project a
            JOIN project b ON a.project_id < b.project_id
            JOIN work_zone wa ON wa.project_id = a.project_id
            JOIN work_zone wb ON wb.project_id = b.project_id
            WHERE (a.planned_start, a.planned_end) OVERLAPS (b.planned_start, b.planned_end)
              AND (ST_Intersects(wa.work_geom, wb.work_geom)
                   OR ST_DWithin(wa.work_geom::geography, wb.work_geom::geography, 100))
              AND (a.project_id = ? OR b.project_id = ?)""";

    private static final String C4_ROAD = """
            SELECT r.road_name AS obj, r.road_grade AS detail
            FROM work_zone w
            JOIN project p ON p.project_id = w.project_id
            JOIN road_segment r ON ST_Intersects(w.work_geom, r.road_geom)
            WHERE p.project_id = ?""";

    private static final String C4_FACILITY = """
            SELECT tf.facility_name AS obj, tf.facility_type AS detail
            FROM work_zone w
            JOIN project p ON p.project_id = w.project_id
            JOIN traffic_facility tf ON ST_Intersects(w.work_geom, tf.facility_geom)
            WHERE p.project_id = ?""";

    private static final String C5 = """
            WITH effective_rule AS (
              SELECT rv.threshold_value
              FROM rule_version rv JOIN conflict_rule cr ON cr.rule_id = rv.rule_id
              WHERE cr.rule_code = 'R-C5' AND rv.verification_status='verified'
                AND rv.effective_at <= now() AND (rv.expires_at IS NULL OR rv.expires_at > now())
              ORDER BY rv.version_no DESC LIMIT 1
            )
            SELECT sp.place_name AS obj, sp.place_type AS detail,
                   ROUND(ST_Distance(w.work_geom::geography, sp.place_geom::geography)) AS dist_m,
                   (SELECT threshold_value FROM effective_rule) AS threshold_m
            FROM work_zone w
            JOIN project p ON p.project_id = w.project_id
            JOIN sensitive_place sp
              ON ST_DWithin(w.work_geom::geography, sp.place_geom::geography,
                            (SELECT threshold_value FROM effective_rule))
            WHERE p.project_id = ? ORDER BY dist_m""";

    private static final String C6 = """
            SELECT r.road_name AS obj, rr.accepted_at::text AS restored_at
            FROM project p
            JOIN work_zone w ON w.project_id = p.project_id
            JOIN road_segment r ON ST_Intersects(w.work_geom, r.road_geom)
            JOIN road_restoration rr ON rr.road_segment_id = r.segment_id
            WHERE p.project_id = ? AND rr.accepted_at > now() - interval '1 year'""";

    @GetMapping("/{projectId}")
    public Map<String, Object> detect(@PathVariable Long projectId) {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("c1_空间冲突", jdbc.queryForList(C1, projectId));

        List<Map<String, Object>> c4 = new ArrayList<>(jdbc.queryForList(C4_ROAD, projectId));
        c4.addAll(jdbc.queryForList(C4_FACILITY, projectId));

        result.put("c2_安全距离", jdbc.queryForList(C2, projectId));
        result.put("c3_跨项目时间冲突", jdbc.queryForList(C3, projectId, projectId));
        result.put("c4_交通影响", c4);
        result.put("c5_敏感场所", jdbc.queryForList(C5, projectId));
        result.put("c6_重复开挖", jdbc.queryForList(C6, projectId));
        return result;
    }

    /** 风险详情：某条冲突记录的判断依据 / 规则版本 / 评估 / 处置 */
    @GetMapping("/record/{id}")
    public Map<String, Object> recordDetail(@PathVariable Long id) {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("conflict", jdbc.queryForMap(
                "SELECT pc.conflict_id, pc.project_id, p.project_name, pc.related_object_type, pc.related_object_id, " +
                "       pc.status, pc.detected_at, ct.type_code, ct.type_name " +
                "FROM project_conflict pc " +
                "JOIN conflict_type ct ON ct.type_id = pc.type_id " +
                "JOIN project p ON p.project_id = pc.project_id " +
                "WHERE pc.conflict_id = ?", id));
        result.put("assessments", jdbc.queryForList(
                "SELECT ca.assessment_id, ca.result, ca.reason, ca.assessed_at, " +
                "       rv.version_no, rv.threshold_value, rv.threshold_unit, cr.rule_name, cr.handling " +
                "FROM conflict_assessment ca " +
                "JOIN rule_version rv ON rv.version_id = ca.version_id " +
                "JOIN conflict_rule cr ON cr.rule_id = rv.rule_id " +
                "WHERE ca.conflict_id = ? ORDER BY ca.assessed_at", id));
        result.put("resolutions", jdbc.queryForList(
                "SELECT cr.resolution_id, u.unit_name AS responsible_unit, cr.measure, cr.review_conclusion, cr.reviewed_at " +
                "FROM conflict_resolution cr JOIN owner_unit u ON u.unit_id = cr.responsible_unit_id " +
                "WHERE cr.conflict_id = ?", id));
        return result;
    }

    // ===== 六类冲突检测（返回对象 ID，用于落库）=====
    private static final String C1_IDS =
            "SELECT 1 AS type_id, 'pipeline' AS obj_type, pl.pipeline_id AS obj_id, w.work_zone_id " +
            "FROM work_zone w JOIN project p ON p.project_id = w.project_id " +
            "JOIN pipeline pl ON ST_Intersects(w.work_geom, pl.pipeline_geom) WHERE p.project_id = ?";

    private static final String C2_IDS =
            "SELECT 2 AS type_id, 'pipeline' AS obj_type, pl.pipeline_id AS obj_id, w.work_zone_id " +
            "FROM work_zone w JOIN project p ON p.project_id = w.project_id " +
            "JOIN pipeline pl ON NOT ST_Intersects(w.work_geom, pl.pipeline_geom) " +
            "AND ST_DWithin(w.work_geom::geography, pl.pipeline_geom::geography, " +
            "  (SELECT threshold_value FROM rule_version rv JOIN conflict_rule cr ON cr.rule_id = rv.rule_id " +
            "   WHERE cr.rule_code='R-C2' AND rv.verification_status='verified' AND rv.effective_at<=now() " +
            "   AND (rv.expires_at IS NULL OR rv.expires_at>now()) ORDER BY rv.version_no DESC LIMIT 1)) " +
            "WHERE p.project_id = ?";

    private static final String C3_IDS =
            "SELECT 3 AS type_id, 'project' AS obj_type, other.project_id AS obj_id, w.work_zone_id " +
            "FROM project p JOIN project other ON p.project_id <> other.project_id " +
            "JOIN work_zone w ON w.project_id = p.project_id " +
            "JOIN work_zone wo ON wo.project_id = other.project_id " +
            "WHERE p.project_id = ? AND (p.planned_start, p.planned_end) OVERLAPS (other.planned_start, other.planned_end) " +
            "AND (ST_Intersects(w.work_geom, wo.work_geom) OR ST_DWithin(w.work_geom::geography, wo.work_geom::geography, 100))";

    private static final String C4_ROAD_IDS =
            "SELECT 4 AS type_id, 'road' AS obj_type, r.segment_id AS obj_id, w.work_zone_id " +
            "FROM work_zone w JOIN project p ON p.project_id = w.project_id " +
            "JOIN road_segment r ON ST_Intersects(w.work_geom, r.road_geom) WHERE p.project_id = ?";

    private static final String C4_FACILITY_IDS =
            "SELECT 4 AS type_id, 'traffic' AS obj_type, tf.facility_id AS obj_id, w.work_zone_id " +
            "FROM work_zone w JOIN project p ON p.project_id = w.project_id " +
            "JOIN traffic_facility tf ON ST_Intersects(w.work_geom, tf.facility_geom) WHERE p.project_id = ?";

    private static final String C5_IDS =
            "SELECT 5 AS type_id, 'sensitive_place' AS obj_type, sp.place_id AS obj_id, w.work_zone_id " +
            "FROM work_zone w JOIN project p ON p.project_id = w.project_id " +
            "JOIN sensitive_place sp ON ST_DWithin(w.work_geom::geography, sp.place_geom::geography, " +
            "  (SELECT threshold_value FROM rule_version rv JOIN conflict_rule cr ON cr.rule_id = rv.rule_id " +
            "   WHERE cr.rule_code='R-C5' AND rv.verification_status='verified' AND rv.effective_at<=now() " +
            "   AND (rv.expires_at IS NULL OR rv.expires_at>now()) ORDER BY rv.version_no DESC LIMIT 1)) " +
            "WHERE p.project_id = ?";

    private static final String C6_IDS =
            "SELECT 6 AS type_id, 'road' AS obj_type, r.segment_id AS obj_id, w.work_zone_id " +
            "FROM project p JOIN work_zone w ON w.project_id = p.project_id " +
            "JOIN road_segment r ON ST_Intersects(w.work_geom, r.road_geom) " +
            "JOIN road_restoration rr ON rr.road_segment_id = r.segment_id " +
            "WHERE p.project_id = ? AND rr.accepted_at > now() - interval '1 year'";

    /** 冲突识别落库：建批次 → 六类检测 → 去重 → 写冲突+评估（事务） */
    @PostMapping("/detect/{projectId}")
    @Transactional
    public Map<String, Object> detectAndPersist(@PathVariable Long projectId, Authentication auth) {
        Long userId = userId(auth.getName());
        Long runId = jdbc.queryForObject(
                "INSERT INTO conflict_detection_run (project_id, run_by) VALUES (?, ?) RETURNING run_id",
                Long.class, projectId, userId);

        List<Map<String, Object>> detected = new ArrayList<>();
        detected.addAll(jdbc.queryForList(C1_IDS, projectId));
        detected.addAll(jdbc.queryForList(C2_IDS, projectId));
        detected.addAll(jdbc.queryForList(C3_IDS, projectId));
        detected.addAll(jdbc.queryForList(C4_ROAD_IDS, projectId));
        detected.addAll(jdbc.queryForList(C4_FACILITY_IDS, projectId));
        detected.addAll(jdbc.queryForList(C5_IDS, projectId));
        detected.addAll(jdbc.queryForList(C6_IDS, projectId));

        int newCount = 0, existCount = 0;
        for (Map<String, Object> d : detected) {
            Long typeId = ((Number) d.get("type_id")).longValue();
            String objType = (String) d.get("obj_type");
            Long objId = d.get("obj_id") == null ? null : ((Number) d.get("obj_id")).longValue();
            Long zoneId = d.get("work_zone_id") == null ? null : ((Number) d.get("work_zone_id")).longValue();

            // 去重：同项目+类型+对象 未关闭冲突是否已存在（与 uq_conflict_active 语义一致）
            Integer existing = jdbc.queryForObject(
                    "SELECT count(*) FROM project_conflict WHERE project_id=? AND type_id=? " +
                    "AND COALESCE(related_object_type,'')=COALESCE(?,'') AND COALESCE(related_object_id,0)=COALESCE(?,0) " +
                    "AND status IN ('open','processing')",
                    Integer.class, projectId, typeId, objType, objId);
            if (existing > 0) { existCount++; continue; }

            Long conflictId = jdbc.queryForObject(
                    "INSERT INTO project_conflict (project_id, type_id, related_object_type, related_object_id, work_zone_id, status, run_id) " +
                    "VALUES (?, ?, ?, ?, ?, 'open', ?) RETURNING conflict_id",
                    Long.class, projectId, typeId, objType, objId, zoneId, runId);

            Long versionId = currentVersionId(typeId);
            if (versionId != null) {
                jdbc.update("INSERT INTO conflict_assessment (conflict_id, version_id, result, reason, assessed_by) " +
                        "VALUES (?, ?, 'risk_found', ?, ?)", conflictId, versionId, "自动识别", userId);
            }
            newCount++;
        }

        Map<String, Object> result = new LinkedHashMap<>();
        result.put("run_id", runId);
        result.put("total_detected", detected.size());
        result.put("new_conflicts", newCount);
        result.put("existing_conflicts", existCount);
        return result;
    }

    private Long currentVersionId(Long typeId) {
        List<Map<String, Object>> rows = jdbc.queryForList(
                "SELECT rv.version_id FROM rule_version rv JOIN conflict_rule cr ON cr.rule_id = rv.rule_id " +
                "WHERE cr.type_id = ? AND rv.verification_status = 'verified' AND rv.effective_at <= now() " +
                "AND (rv.expires_at IS NULL OR rv.expires_at > now()) ORDER BY rv.version_no DESC LIMIT 1", typeId);
        return rows.isEmpty() ? null : ((Number) rows.get(0).get("version_id")).longValue();
    }

    private Long userId(String username) {
        return jdbc.queryForObject("SELECT user_id FROM sys_user WHERE username = ?", Long.class, username);
    }
}
