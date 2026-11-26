-- ============================================================================
-- 城脉·智枢 冒烟测试 v1 —— 验证建表与演示数据正确加载
-- 跑完 01_schema.sql + 02_mock_data.sql 后执行：
--   psql -d chengmai -f 03_verify.sql
-- ============================================================================

-- 1) 表数量应 = 28
SELECT '表数量' AS check_item, count(*) AS result FROM information_schema.tables
WHERE table_schema = 'public' AND table_type = 'BASE TABLE';

-- 2) C1 空间相交：施工区 701 与燃气管 201 / 供水管 202 应相交
SELECT 'C1 燃气管相交' AS check_item,
       ST_Intersects(w.work_geom, p.pipeline_geom) AS result
FROM work_zone w, pipeline p
WHERE w.work_zone_id = 701 AND p.pipeline_id = 201;

SELECT 'C1 供水管相交' AS check_item,
       ST_Intersects(w.work_geom, p.pipeline_geom) AS result
FROM work_zone w, pipeline p
WHERE w.work_zone_id = 701 AND p.pipeline_id = 202;

-- 3) C2 安全距离：电力电缆 203 与施工区不相交，但 50m 内（geography 米制距离）
SELECT 'C2 电力电缆相交(应为false)' AS check_item,
       ST_Intersects(w.work_geom, p.pipeline_geom) AS result
FROM work_zone w, pipeline p
WHERE w.work_zone_id = 701 AND p.pipeline_id = 203;

SELECT 'C2 电力电缆50m内(应为true)' AS check_item,
       ST_DWithin(w.work_geom::geography, p.pipeline_geom::geography, 50) AS result
FROM work_zone w, pipeline p
WHERE w.work_zone_id = 701 AND p.pipeline_id = 203;

-- 4) C5 敏感场所：树人小学 301 距施工区 200m 内
SELECT 'C5 小学200m内(应为true)' AS check_item,
       ST_DWithin(w.work_geom::geography, s.place_geom::geography, 200) AS result
FROM work_zone w, sensitive_place s
WHERE w.work_zone_id = 701 AND s.place_id = 301;

-- 5) 多跳关联：项目 501 → 管线 → 权属单位（应返回 燃气/供水/电力 三家单位）
SELECT DISTINCT u.unit_name
FROM project pr
JOIN project_pipeline pp ON pp.project_id = pr.project_id
JOIN pipeline p          ON p.pipeline_id = pp.pipeline_id
JOIN owner_unit u        ON u.unit_id = p.owner_unit_id
WHERE pr.project_id = 501;

-- 6) 冲突汇总：项目 501 的各类冲突数量
SELECT ct.type_code, ct.type_name, count(pc.conflict_id) AS cnt
FROM project_conflict pc
JOIN conflict_type ct ON ct.type_id = pc.type_id
WHERE pc.project_id = 501
GROUP BY ct.type_code, ct.type_name
ORDER BY ct.type_code;
