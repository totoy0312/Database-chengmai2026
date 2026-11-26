<template>
  <div class="view">
    <div class="view-head"><div><h2>系统管理</h2><span class="view-sub">操作日志与规则配置</span></div></div>

    <el-tabs v-model="tab" class="card" style="padding:0 16px">
      <el-tab-pane label="操作日志" name="logs">
        <el-table :data="logs" style="width:100%" :header-cell-style="{ background: '#f8f9fb', color: '#6b7280' }">
          <el-table-column prop="log_id" label="ID" width="70" />
          <el-table-column prop="operator" label="操作人" width="120" />
          <el-table-column prop="operation_type" label="操作类型" width="100">
            <template #default="{ row }"><el-tag size="small" :type="opType(row.operation_type)">{{ row.operation_type }}</el-tag></template>
          </el-table-column>
          <el-table-column prop="target_table" label="目标表" width="140" />
          <el-table-column prop="target_id" label="目标ID" width="90" />
          <el-table-column prop="operation_time" label="时间" min-width="160" />
          <el-table-column prop="after_data" label="变更内容" min-width="200" />
        </el-table>
      </el-tab-pane>

      <el-tab-pane label="规则配置" name="rules">
        <el-table :data="rules" style="width:100%" :header-cell-style="{ background: '#f8f9fb', color: '#6b7280' }">
          <el-table-column prop="rule_code" label="规则编号" width="100" />
          <el-table-column prop="rule_name" label="规则名称" min-width="150" />
          <el-table-column prop="type_name" label="冲突类型" width="140" />
          <el-table-column prop="version_no" label="版本" width="70" />
          <el-table-column label="阈值" width="120">
            <template #default="{ row }">{{ row.threshold_value != null ? row.threshold_value + (row.threshold_unit || '') : '—' }}</template>
          </el-table-column>
          <el-table-column prop="verification_status" label="状态" width="100" />
          <el-table-column prop="effective_at" label="生效时间" min-width="160" />
        </el-table>
      </el-tab-pane>
    </el-tabs>
  </div>
</template>

<script setup>
import { ref, onMounted } from 'vue'
import api from '../api'

const tab = ref('logs')
const logs = ref([])
const rules = ref([])

const opType = t => ({ INSERT: 'primary', UPDATE: 'warning', APPROVE: 'success', REVIEW: 'info' }[t] || 'info')

onMounted(async () => {
  const [l, r] = await Promise.all([api.get('/logs'), api.get('/rules')])
  logs.value = l.data
  rules.value = r.data
})
</script>

<style scoped>
.view { height: 100%; display: flex; flex-direction: column; gap: 16px; overflow-y: auto; }
.view-head h2 { margin: 0; font-size: 20px; }
.view-sub { color: var(--text-3); font-size: 12px; }
</style>
