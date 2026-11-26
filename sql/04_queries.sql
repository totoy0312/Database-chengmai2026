-- ============================================================================
-- 城脉·智枢 六类冲突【真实检测查询】v1
-- 与 02_mock_data.sql 里预置的 project_conflict 记录不同：
-- 本文件是「用 SQL 从几何/时间数据现场算出来」的检测逻辑，演示时跑的就是这些。
-- 全部只读，可反复执行。
--
-- 空间约定：SRID=4326；米级距离一律 ::geography（不拿经纬度差当米）。
-- ============================================================================

-- ============================================================================
-- C1 道路—管线空间冲突：施工面 与 管线线 相交
-- ============================================================================
SELECT p.project_no,
       w.zone_name,
       pl.pipeline_code,
       pl.pipeline_type,
       'C1' AS conflict_type
FROM work_zone w
JOIN project p  ON p.project_id  = w.project_id
JOIN pipeline pl ON ST_Intersects(w.work_geom, pl.pipeline_geom)
WHERE p.project_id = 501
ORDER BY pl.pipeline_code;

-- ============================================================================
-- C2 安全距离冲突：距离低于「当前生效规则版本」阈值，但不直接相交
--   阈值来自 rule_version，而不是写死常数（体现规则版本化）
-- ============================================================================
WITH effective_rule AS (
    SELECT rv.version_no, rv.threshold_value, rv.threshold_unit
    FROM rule_version rv
    JOIN conflict_rule cr ON cr.rule_id = rv.rule_id
    WHERE cr.rule_code = 'R-C2'
      AND rv.verification_status = 'verified'
      AND rv.effective_at <= now()
      AND (rv.expires_at IS NULL OR rv.expires_at > now())
    ORDER BY rv.version_no DESC
    LIMIT 1
)
SELECT p.project_no,
       pl.pipeline_code,
       pl.pipeline_type,
       ROUND(ST_Distance(w.work_geom::geography, pl.pipeline_geom::geography)) AS dist_m,
       er.threshold_value  AS threshold_m,
       er.version_no       AS rule_version,
       'C2' AS conflict_type
FROM work_zone w
JOIN project p  ON p.project_id = w.project_id
JOIN pipeline pl
      ON NOT ST_Intersects(w.work_geom, pl.pipeline_geom)
     AND ST_DWithin(w.work_geom::geography, pl.pipeline_geom::geography,
                    (SELECT threshold_value FROM effective_rule))
CROSS JOIN effective_rule er
WHERE p.project_id = 501;

-- ============================================================================
-- C3 跨项目时间冲突：空间影响范围相交 且 施工时段重叠（OVERLAPS）
-- ============================================================================
SELECT a.project_no AS proj_a,
       b.project_no AS proj_b,
       wa.zone_name AS zone_a,
       wb.zone_name AS zone_b,
       'C3' AS conflict_type
FROM project a
JOIN project b ON a.project_id < b.project_id
JOIN work_zone wa ON wa.project_id = a.project_id
JOIN work_zone wb ON wb.project_id = b.project_id
WHERE (a.planned_start, a.planned_end) OVERLAPS (b.planned_start, b.planned_end)
  AND ( ST_Intersects(wa.work_geom, wb.work_geom)
     OR ST_DWithin(wa.work_geom::geography, wb.work_geom::geography, 100) );

-- ============================================================================
-- C4 交通影响：施工区占用道路 / 施工区内交通设施（公交站）
-- ============================================================================
-- C4a 施工区与道路相交（占道）
SELECT p.project_no,
       r.road_name  AS affected_road,
       r.road_grade,
       'C4' AS conflict_type
FROM work_zone w
JOIN project p    ON p.project_id = w.project_id
JOIN road_segment r ON ST_Intersects(w.work_geom, r.road_geom)
WHERE p.project_id = 501;

-- C4b 施工区内的交通设施
SELECT p.project_no,
       tf.facility_name AS affected_facility,
       tf.facility_type,
       'C4' AS conflict_type
FROM work_zone w
JOIN project p       ON p.project_id = w.project_id
JOIN traffic_facility tf ON ST_Intersects(w.work_geom, tf.facility_geom)
WHERE p.project_id = 501;

-- ============================================================================
-- C5 敏感场所影响：施工活动与敏感场所空间邻近，距离低于阈值（规则版本驱动）
-- ============================================================================
WITH effective_rule AS (
    SELECT rv.threshold_value
    FROM rule_version rv
    JOIN conflict_rule cr ON cr.rule_id = rv.rule_id
    WHERE cr.rule_code = 'R-C5'
      AND rv.verification_status = 'verified'
      AND rv.effective_at <= now()
      AND (rv.expires_at IS NULL OR rv.expires_at > now())
    ORDER BY rv.version_no DESC
    LIMIT 1
)
SELECT p.project_no,
       sp.place_name,
       sp.place_type,
       ROUND(ST_Distance(w.work_geom::geography, sp.place_geom::geography)) AS dist_m,
       (SELECT threshold_value FROM effective_rule) AS threshold_m,
       'C5' AS conflict_type
FROM work_zone w
JOIN project p ON p.project_id = w.project_id
JOIN sensitive_place sp
      ON ST_DWithin(w.work_geom::geography, sp.place_geom::geography,
                    (SELECT threshold_value FROM effective_rule))
WHERE p.project_id = 501
ORDER BY dist_m;

-- ============================================================================
-- C6 重复开挖：新项目施工区 与 近期已恢复路段 空间重叠
-- ============================================================================
SELECT p.project_no,
       r.road_name      AS restored_road,
       rr.accepted_at   AS restored_at,
       rr.restore_desc,
       'C6' AS conflict_type
FROM project p
JOIN work_zone w        ON w.project_id = p.project_id
JOIN road_segment r     ON ST_Intersects(w.work_geom, r.road_geom)
JOIN road_restoration rr ON rr.road_segment_id = r.segment_id
WHERE p.project_id = 502
  AND rr.accepted_at > now() - interval '1 year';

-- ============================================================================
-- 多跳关联查询（申报第五节要求至少两条）
-- ============================================================================
-- ① 某工程的管线权属单位：Project → ProjectPipeline → Pipeline → OwnerUnit（M:N 拆解）
SELECT DISTINCT pr.project_no, u.unit_name, u.unit_type
FROM project pr
JOIN project_pipeline pp ON pp.project_id = pr.project_id
JOIN pipeline p          ON p.pipeline_id  = pp.pipeline_id
JOIN owner_unit u        ON u.unit_id      = p.owner_unit_id
WHERE pr.project_id = 501;

-- ② 某工程的管线审核结论：Project → ProjectPipeline → PipelineReview → ReviewVersion
SELECT pr.project_no,
       u.unit_name AS review_unit,
       prv.review_round,
       prv.conclusion,
       prv.opinion
FROM project pr
JOIN project_pipeline pp     ON pp.project_id = pr.project_id
JOIN pipeline_review prv0    ON prv0.project_pipeline_id = pp.project_pipeline_id
JOIN owner_unit u            ON u.unit_id = prv0.review_unit_id
JOIN pipeline_review_version prv ON prv.review_id = prv0.review_id AND prv.is_current
WHERE pr.project_id = 501;

-- ③ 追溯某次冲突判断使用的规则：Conflict → Assessment → RuleVersion → ConflictRule
SELECT pc.conflict_id,
       ct.type_code,
       cr.rule_name,
       rv.version_no,
       rv.threshold_value,
       ca.result,
       ca.assessed_at
FROM project_conflict pc
JOIN conflict_type ct          ON ct.type_id   = pc.type_id
JOIN conflict_assessment ca    ON ca.conflict_id = pc.conflict_id
JOIN rule_version rv           ON rv.version_id = ca.version_id
JOIN conflict_rule cr          ON cr.rule_id    = rv.rule_id
WHERE pc.project_id = 501
ORDER BY pc.conflict_id;
