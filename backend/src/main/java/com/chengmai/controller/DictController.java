package com.chengmai.controller;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * 数据字典：从 information_schema / pg_constraint 元数据实时读取，与真实库结构一致。
 */
@RestController
@RequestMapping("/api")
public class DictController {

    private final JdbcTemplate jdbc;

    public DictController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/dict")
    public Map<String, Object> dict() {
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("tables", jdbc.queryForList(
                "SELECT table_name FROM information_schema.tables " +
                "WHERE table_schema='public' AND table_type='BASE TABLE' ORDER BY table_name"));
        result.put("columns", jdbc.queryForList(
                "SELECT table_name, column_name, data_type, is_nullable, column_default " +
                "FROM information_schema.columns WHERE table_schema='public' " +
                "ORDER BY table_name, ordinal_position"));
        result.put("primaryKeys", jdbc.queryForList(
                "SELECT tc.table_name, kcu.column_name " +
                "FROM information_schema.table_constraints tc " +
                "JOIN information_schema.key_column_usage kcu ON kcu.constraint_name=tc.constraint_name AND kcu.table_name=tc.table_name " +
                "WHERE tc.table_schema='public' AND tc.constraint_type='PRIMARY KEY' ORDER BY tc.table_name, kcu.ordinal_position"));
        result.put("foreignKeys", jdbc.queryForList(
                "SELECT tc.table_name, kcu.column_name, ccu.table_name AS ref_table, ccu.column_name AS ref_column " +
                "FROM information_schema.table_constraints tc " +
                "JOIN information_schema.key_column_usage kcu ON kcu.constraint_name=tc.constraint_name AND kcu.table_name=tc.table_name " +
                "JOIN information_schema.constraint_column_usage ccu ON ccu.constraint_name=tc.constraint_name " +
                "WHERE tc.table_schema='public' AND tc.constraint_type='FOREIGN KEY' ORDER BY tc.table_name, kcu.column_name"));
        result.put("uniqueConstraints", jdbc.queryForList(
                "SELECT tc.table_name, kcu.column_name " +
                "FROM information_schema.table_constraints tc " +
                "JOIN information_schema.key_column_usage kcu ON kcu.constraint_name=tc.constraint_name AND kcu.table_name=tc.table_name " +
                "WHERE tc.table_schema='public' AND tc.constraint_type='UNIQUE' ORDER BY tc.table_name, kcu.column_name"));
        return result;
    }
}
