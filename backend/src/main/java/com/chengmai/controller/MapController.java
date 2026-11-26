package com.chengmai.controller;

import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * 地图图层：把道路/管线/施工区/敏感场所/交通设施的 geometry 打包成 GeoJSON，
 * 前端 Leaflet 直接渲染。
 */
@RestController
@RequestMapping("/api/map")
public class MapController {

    private final JdbcTemplate jdbc;

    public MapController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    private static final String GEOJSON = """
            SELECT json_build_object(
              'type', 'FeatureCollection',
              'features', COALESCE(json_agg(f), '[]'::json)
            ) AS geojson
            FROM (
              SELECT json_build_object(
                       'type','Feature',
                       'geometry', ST_AsGeoJSON(geom)::json,
                       'properties', props) AS f
              FROM (
                SELECT road_geom AS geom,
                       json_build_object('layer','road','id',segment_id,'name',road_name,'grade',road_grade,'kind','道路') AS props
                FROM road_segment
                UNION ALL
                SELECT pipeline_geom AS geom,
                       json_build_object('layer','pipeline','id',pipeline_id,'name',pipeline_code,'type',pipeline_type,'kind','管线') AS props
                FROM pipeline
                UNION ALL
                SELECT work_geom AS geom,
                       json_build_object('layer','workzone','id',work_zone_id,'name',zone_name,'projectId',project_id,'kind','施工区') AS props
                FROM work_zone
                UNION ALL
                SELECT place_geom AS geom,
                       json_build_object('layer','sensitive','id',place_id,'name',place_name,'type',place_type,'kind','敏感场所') AS props
                FROM sensitive_place
                UNION ALL
                SELECT facility_geom AS geom,
                       json_build_object('layer','facility','id',facility_id,'name',facility_name,'type',facility_type,'kind','交通设施') AS props
                FROM traffic_facility
              ) g
            ) features""";

    @GetMapping(value = "/features", produces = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<String> features() {
        String json = jdbc.queryForObject(GEOJSON, String.class);
        return ResponseEntity.ok().contentType(MediaType.APPLICATION_JSON).body(json);
    }
}
