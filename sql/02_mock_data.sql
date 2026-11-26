-- ============================================================================
-- 城脉·智枢 演示数据 v1（模拟数据）
--
-- 场景：重庆大道燃气管道迁改工程（项目 P-2026-001）占道开挖，
--       周边有燃气管(相交)、供水管(相交)、电力电缆(近而不交)、
--       公交站(交通影响)、树人小学(敏感场所)。
--       另设 P-2026-002 供水维修，与 001 时间空间重叠，演示 C3/C6。
--
-- ⚠️ 本文件所有阈值/距离均为【模拟规则】，仅用于课程演示，非真实工程标准。
-- ============================================================================

-- 前置：需已执行 01_schema.sql；若已插入可先 TRUNCATE
TRUNCATE owner_unit, sys_user, sys_role, sys_user_role, road_segment, pipeline,
         sensitive_place, traffic_facility, project, project_document, work_zone,
         project_schedule, project_pipeline, project_pipeline_segment, conflict_type,
         conflict_rule, rule_version, project_conflict, conflict_assessment,
         conflict_resolution, pipeline_review, pipeline_review_version, permit_approval,
         approval_review, traffic_impact_assessment, traffic_control_plan,
         road_restoration, audit_log RESTART IDENTITY CASCADE;

-- ============================================================================
-- 一、组织与用户
-- ============================================================================
INSERT INTO owner_unit (unit_id, unit_name, org_category, unit_type, contact_name, contact_phone) VALUES
 (1, '重庆市政工程有限公司', 'construction',  NULL,    '王总',   '13800000001'),
 (2, '重庆燃气集团',        'pipeline_owner', '燃气',  '李工',   '13800000002'),
 (3, '重庆水务集团',        'pipeline_owner', '供水',  '王工',   '13800000003'),
 (4, '重庆电力公司',        'pipeline_owner', '电力',  '陈工',   '13800000004'),
 (5, '市住房和城乡建设委员会', 'approval_dept', NULL,   '赵主任', '13800000005'),
 (6, '市公安局交通管理局',  'traffic_dept',   NULL,    '孙警官', '13800000006');

INSERT INTO sys_user (user_id, username, password_hash, real_name, org_id, phone) VALUES
 (10, 'construction', '$2a$10$XGDg5oPsPQpIjmF3GshK/uDWI2x7zoM/FmBMetdnRBv.7Q7C4kl0e', '张工(施工单位)', 1, '13800000011'),  -- 申报人员 密码123456
 (11, 'gas',          '$2a$10$XGDg5oPsPQpIjmF3GshK/uDWI2x7zoM/FmBMetdnRBv.7Q7C4kl0e', '李工(燃气公司)', 2, '13800000012'),  -- 管线权属
 (12, 'water',        '$2a$10$XGDg5oPsPQpIjmF3GshK/uDWI2x7zoM/FmBMetdnRBv.7Q7C4kl0e', '王工(供水公司)', 3, '13800000013'),  -- 管线权属
 (13, 'approver',     '$2a$10$XGDg5oPsPQpIjmF3GshK/uDWI2x7zoM/FmBMetdnRBv.7Q7C4kl0e', '赵工(住建委)', 5, '13800000014'),  -- 审批人员
 (14, 'traffic',      '$2a$10$XGDg5oPsPQpIjmF3GshK/uDWI2x7zoM/FmBMetdnRBv.7Q7C4kl0e', '孙工(交管局)', 6, '13800000015'),  -- 交通管理
 (15, 'admin',        '$2a$10$XGDg5oPsPQpIjmF3GshK/uDWI2x7zoM/FmBMetdnRBv.7Q7C4kl0e', '系统管理员', 5, NULL);       -- 管理员

INSERT INTO sys_role (role_id, role_code, role_name, description) VALUES
 (1, 'CONSTRUCTION',  '施工单位用户',   '项目申请、调整、施工阶段维护'),
 (2, 'PIPELINE_OWNER','管线权属单位',   '管线档案维护、专业审核'),
 (3, 'APPROVER',      '道路审批部门',   '许可决定、施工监管'),
 (4, 'TRAFFIC',       '交通管理部门',   '交通影响审核、交通组织方案'),
 (5, 'ADMIN',         '系统管理员',     '用户/角色/字典维护'),
 (6, 'AUDITOR',       '审计人员',       '只读审计查询');

INSERT INTO sys_user_role (user_id, role_id) VALUES
 (10, 1), (11, 2), (12, 2), (13, 3), (14, 4), (15, 5);

-- ============================================================================
-- 二、空间与设施（SRID 4326，坐标约重庆主城）
-- ============================================================================
-- 道路：重庆大道(东西向主干道)、学府路(南北向次干道)
INSERT INTO road_segment (segment_id, road_name, road_geom, road_grade, lane_count, road_width_m, speed_limit, pass_attr) VALUES
 (101, '重庆大道',
   ST_GeomFromText('LINESTRING(106.5400 29.5500, 106.5800 29.5500)', 4326),
   '主干路', 6, 24.0, 60, '双向通行'),
 (102, '学府路',
   ST_GeomFromText('LINESTRING(106.5600 29.5400, 106.5600 29.5600)', 4326),
   '次干路', 4, 16.0, 40, '双向通行');

-- 管线：燃气(与施工区相交)、供水(相交)、电力电缆(近而不交 → 演示 C2 安全距离)
INSERT INTO pipeline (pipeline_id, pipeline_code, pipeline_type, owner_unit_id, pipeline_geom, depth_m, diameter_mm, data_accuracy, data_source, verification_status, collected_at) VALUES
 (201, 'GAS-001', '燃气',
  2, ST_GeomFromText('LINESTRING(106.5500 29.5500, 106.5700 29.5500)', 4326),
  1.20, 300, '精确', '竣工图纸', 'verified', '2025-06-01 10:00:00+08'),
 (202, 'WAT-001', '供水',
  3, ST_GeomFromText('LINESTRING(106.5600 29.5450, 106.5600 29.5550)', 4326),
  1.50, 500, '精确', '竣工图纸', 'verified', '2025-06-01 10:00:00+08'),
 (203, 'ELE-001', '电力',
  4, ST_GeomFromText('LINESTRING(106.5500 29.5523, 106.5700 29.5523)', 4326),
  0.80, 200, '较精确', '物探报告', 'verified', '2025-07-15 10:00:00+08');

-- 敏感场所：树人小学、人民医院
INSERT INTO sensitive_place (place_id, place_name, place_geom, place_type, manage_unit, impact_attr) VALUES
 (301, '树人小学',
  ST_GeomFromText('POINT(106.5620 29.5530)', 4326), '学校', '区教委', '噪声敏感、放学高峰'),
 (302, '人民医院',
  ST_GeomFromText('POINT(106.5550 29.5535)', 4326), '医院', '区卫健委', '噪声/振动敏感');

-- 交通设施：公交站
INSERT INTO traffic_facility (facility_id, facility_name, facility_geom, facility_type, function_desc) VALUES
 (401, '重庆大道中段公交站',
  ST_GeomFromText('POINT(106.5580 29.5500)', 4326), '公交站', '2路/8路停靠');

-- ============================================================================
-- 三、项目与计划
-- ============================================================================
-- 项目 500：已完成的历史翻修工程（用于 C6 重复开挖）；501：燃气迁改（主线）；502：供水维修（C3 时间重叠）
INSERT INTO project (project_id, project_no, project_name, applicant_unit_id, applicant_user_id, project_type, location_desc, planned_start, planned_end, status) VALUES
 (500, 'P-2026-000', '重庆大道路面翻修工程（已完成）', 1, 10, '翻修',
  '重庆大道中段', '2026-05-10 08:00:00+08', '2026-06-15 18:00:00+08', 'accepted'),
 (501, 'P-2026-001', '重庆大道燃气管道迁改工程', 1, 10, '占道开挖',
  '重庆大道与学府路交叉口东侧 300m', '2026-11-20 08:00:00+08', '2026-12-10 18:00:00+08', 'under_review'),
 (502, 'P-2026-002', '重庆大道供水管道维修工程', 1, 10, '维修',
  '重庆大道中段（交叉口东侧 500m）', '2026-11-25 08:00:00+08', '2026-12-05 18:00:00+08', 'submitted');

INSERT INTO project_document (document_id, project_id, doc_type, file_uri, version_no, uploaded_by, audit_status) VALUES
 (601, 501, '施工方案',   'file:///docs/p501_plan_v1.pdf', 1, 10, 'pending'),
 (602, 501, '占道申请书', 'file:///docs/p501_apply_v1.pdf', 1, 10, 'pending');

INSERT INTO work_zone (work_zone_id, project_id, zone_name, work_geom, work_type) VALUES
 (701, 501, '燃气迁改开挖区',
   ST_GeomFromText('POLYGON((106.5550 29.5480, 106.5650 29.5480, 106.5650 29.5520, 106.5550 29.5520, 106.5550 29.5480))', 4326),
   '开挖'),
 (702, 502, '供水维修开挖区',
   ST_GeomFromText('POLYGON((106.5600 29.5490, 106.5660 29.5490, 106.5660 29.5510, 106.5600 29.5510, 106.5600 29.5490))', 4326),
   '维修');

INSERT INTO project_schedule (schedule_id, project_id, work_zone_id, activity_type, planned_start, planned_end, daily_start, daily_end, status) VALUES
 (801, 501, 701, '管线迁改', '2026-11-20 08:00:00+08', '2026-12-10 18:00:00+08', '08:00', '18:00', 'planned'),
 (802, 502, 702, '管道维修', '2026-11-25 08:00:00+08', '2026-12-05 18:00:00+08', '08:00', '18:00', 'planned');

-- 项目-管线关联
INSERT INTO project_pipeline (project_pipeline_id, project_id, pipeline_id, relation_status, check_status, risk_level, checked_at) VALUES
 (901, 501, 201, 'related',     'needs_review', 'high',   '2026-11-15 09:00:00+08'),
 (902, 501, 202, 'related',     'needs_review', 'medium', '2026-11-15 09:05:00+08'),
 (903, 501, 203, 'pending_check','pending',      NULL,     NULL);

INSERT INTO project_pipeline_segment (segment_id, project_pipeline_id, segment_no, segment_geom, planned_start, planned_end, check_status) VALUES
 (1001, 901, 'G-01', ST_GeomFromText('LINESTRING(106.5560 29.5500, 106.5640 29.5500)', 4326), '2026-11-20 08:00:00+08', '2026-12-10 18:00:00+08', 'pending'),
 (1002, 902, 'W-01', ST_GeomFromText('LINESTRING(106.5600 29.5480, 106.5600 29.5520)', 4326), '2026-11-20 08:00:00+08', '2026-12-10 18:00:00+08', 'pending'),
 (1003, 903, 'E-01', ST_GeomFromText('LINESTRING(106.5560 29.5523, 106.5640 29.5523)', 4326), '2026-11-20 08:00:00+08', '2026-12-10 18:00:00+08', 'pending');

-- ============================================================================
-- 四、规则与冲突（六类代表性冲突 C1–C6）
-- ============================================================================
INSERT INTO conflict_type (type_id, type_code, type_name, category) VALUES
 (1, 'C1', '道路—管线空间冲突', '空间'),
 (2, 'C2', '安全距离冲突',      '安全距离'),
 (3, 'C3', '跨项目时间冲突',    '时间'),
 (4, 'C4', '交通影响',          '交通'),
 (5, 'C5', '敏感场所影响',      '环境'),
 (6, 'C6', '重复开挖',          '重复开挖');

INSERT INTO conflict_rule (rule_id, rule_code, rule_name, type_id, object_type, condition_desc, severity, handling, is_active) VALUES
 (101, 'R-C1', '道路管线空间相交', 1, 'pipeline', '施工面与管线线相交', 'high',   '现场核实、保护、调整范围', TRUE),
 (102, 'R-C2', '安全距离',         2, 'pipeline', '距离低于适用阈值',   'high',   '专业评估、避让',           TRUE),
 (103, 'R-C3', '跨项目时间重叠',   3, 'project',  '空间影响相交且时段重叠', 'medium', '错峰、联合施工',        TRUE),
 (104, 'R-C4', '交通设施受影响',   4, 'traffic',  '施工影响车道/公交站', 'medium', '绕行、围挡、交通疏导',    TRUE),
 (105, 'R-C5', '敏感场所邻近',     5, 'sensitive_place', '空间邻近且时段受限', 'medium', '调整时段、降低噪声',   TRUE),
 (106, 'R-C6', '重复开挖',         6, 'project',  '近期已恢复路段再次开挖', 'medium', '联合排期、合并工程',      TRUE);

-- 规则版本（模拟阈值：安全距离 50m，敏感场所 200m）
INSERT INTO rule_version (version_id, rule_id, version_no, threshold_value, threshold_unit, condition_config, source_reference, verification_status, effective_at) VALUES
 (201, 101, 1, NULL,  NULL, '{"type":"intersects"}',                    '模拟规则-课程演示', 'verified', '2026-01-01 00:00:00+08'),
 (202, 102, 1, 50.0, 'm',  '{"type":"distance","op":"<","unit":"m"}',  '模拟规则-课程演示', 'verified', '2026-01-01 00:00:00+08'),
 (203, 103, 1, NULL,  NULL, '{"type":"time_overlap"}',                  '模拟规则-课程演示', 'verified', '2026-01-01 00:00:00+08'),
 (204, 104, 1, NULL,  NULL, '{"type":"facility_affected"}',             '模拟规则-课程演示', 'verified', '2026-01-01 00:00:00+08'),
 (205, 105, 1, 200.0,'m',  '{"type":"distance","op":"<","unit":"m"}',  '模拟规则-课程演示', 'verified', '2026-01-01 00:00:00+08'),
 (206, 106, 1, NULL,  NULL, '{"type":"recent_restored"}',               '模拟规则-课程演示', 'verified', '2026-01-01 00:00:00+08');

-- 冲突记录（预置结果，实际检测逻辑见 03 周查询脚本）
INSERT INTO project_conflict (conflict_id, project_id, type_id, related_object_type, related_object_id, work_zone_id, status, detected_at) VALUES
 (301, 501, 1, 'pipeline', 201, 701, 'open', '2026-11-20 09:00:00+08'),        -- C1 燃气相交
 (302, 501, 1, 'pipeline', 202, 701, 'open', '2026-11-20 09:00:00+08'),        -- C1 供水相交
 (303, 501, 2, 'pipeline', 203, 701, 'processing', '2026-11-18 10:00:00+08'),  -- C2 电力电缆安全距离
 (304, 501, 4, 'traffic',  401, 701, 'open', '2026-11-15 09:30:00+08'),        -- C4 公交站
 (305, 501, 5, 'sensitive_place', 301, 701, 'open', '2026-11-15 09:30:00+08'), -- C5 树人小学
 (306, 502, 3, 'project',  501, 702, 'open', '2026-11-10 14:00:00+08'),        -- C3 与 501 时间重叠
 (307, 502, 6, 'project',  500, 702, 'open', '2026-11-05 11:00:00+08');        -- C6 重复开挖（500 已于6月恢复重庆大道）

INSERT INTO conflict_assessment (assessment_id, conflict_id, version_id, input_snapshot, result, reason, assessed_by) VALUES
 (351, 301, 201, '{"geom":"work_zone∩GAS-001"}', 'risk_found', '施工面与燃气管线相交', 10),
 (352, 302, 201, '{"geom":"work_zone∩WAT-001"}', 'risk_found', '施工面与供水管线相交', 10),
 (353, 303, 202, '{"distance_m":33}', 'risk_found', '距电力电缆约33m < 50m阈值', 10),
 (354, 304, 204, '{"facility":"公交站"}', 'risk_found', '公交站位于施工区内', 14),
 (355, 305, 205, '{"distance_m":110}', 'risk_found', '距树人小学约110m < 200m阈值', 14),
 (356, 306, 203, '{"overlap":true}', 'risk_found', '与P-2026-001时段重叠', 10),
 (357, 307, 206, '{"restored":true}', 'manual_review', '重庆大道于6月已恢复，502再次开挖需联合排期', 10);

INSERT INTO conflict_resolution (resolution_id, conflict_id, responsible_unit_id, measure, deadline, submit_result, reviewed_by, review_conclusion, reviewed_at) VALUES
 (401, 303, 4, '电力电缆上方增设防护盖板并人工监护', '2026-11-25 18:00:00+08', '已提交监护方案', 13, 'passed', '2026-11-16 10:00:00+08');

-- ============================================================================
-- 五、审核与审批（管线单位审核 → 审批部门许可）
-- ============================================================================
INSERT INTO pipeline_review (review_id, project_pipeline_id, review_unit_id, status) VALUES
 (501, 901, 2, 'approved'),
 (502, 902, 3, 'supplement');

INSERT INTO pipeline_review_version (review_version_id, review_id, review_round, opinion, conclusion, submitted_by, is_current) VALUES
 (601, 501, 1, '同意迁改，施工前须人工探明燃气管走向', 'approved',   11, TRUE),
 (602, 502, 1, '需补充供水管压力检测报告',         'supplement', 12, TRUE);

INSERT INTO permit_approval (approval_id, project_id, approver_id, approval_round, approval_result, approval_basis, is_current) VALUES
 (701, 501, 13, 1, 'approved', '燃气单位已审核同意；供水单位补充材料中，先行附条件许可', TRUE);

INSERT INTO approval_review (approval_id, review_version_id) VALUES
 (701, 601);

-- ============================================================================
-- 六、交通影响与道路恢复
-- ============================================================================
INSERT INTO traffic_impact_assessment (assessment_id, project_id, work_zone_id, road_segment_id, facility_id, basis, result, assessed_by) VALUES
 (801, 501, 701, 101, 401, '施工面占用重庆大道一条车道并靠近公交站', 'impacted', 14);

INSERT INTO traffic_control_plan (plan_id, project_id, plan_name, detour_route, fence_layout, traffic_sign, staff_arrangement, plan_version, status) VALUES
 (901, 501, '重庆大道交通组织方案 v1', '经学府路绕行', '施工区东侧50m设置围挡', '设置减速、导流标志', '2名疏导员', 1, 'draft');

INSERT INTO road_restoration (restoration_id, project_id, road_segment_id, restore_desc, accepted_by, accept_conclusion, accepted_at) VALUES
 (1001, 500, 101, '沥青路面恢复完毕', 13, 'passed', '2026-06-20 10:00:00+08');

-- 施工计划变更：502 原计划 11-25~12-05，改为 11-28~12-08
INSERT INTO plan_change (change_id, project_id, original_start, original_end, new_start, new_end, reason, changed_by, recheck_needed) VALUES
 (2001, 502, '2026-11-25 08:00:00+08', '2026-12-05 18:00:00+08', '2026-11-28 08:00:00+08', '2026-12-08 18:00:00+08',
  '管线探测延迟，调整施工时间', 10, TRUE);

-- ============================================================================
-- 七、审计日志
-- ============================================================================
INSERT INTO audit_log (log_id, operator_id, operation_type, target_table, target_id, before_data, after_data) VALUES
 (1101, 10, 'INSERT', 'project',  '501', NULL, '{"project_no":"P-2026-001"}'),
 (1102, 13, 'APPROVE','permit_approval', '701', '{"status":"under_review"}', '{"status":"approved"}');

-- ============================================================================
-- 重置自增序列：本文件全部显式指定了主键，若不重置，后续 App 自动插入会撞主键
-- ============================================================================
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT c.table_name, c.column_name
    FROM information_schema.columns c
    WHERE c.table_schema = 'public'
      AND c.column_default LIKE 'nextval(%'
  LOOP
    EXECUTE format(
      'SELECT setval(pg_get_serial_sequence(%L, %L), COALESCE((SELECT max(%I) FROM %I), 1))',
      r.table_name, r.column_name, r.column_name, r.table_name
    );
  END LOOP;
END $$;
