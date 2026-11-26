<template>
  <div class="view">
    <div class="view-head">
      <div><h2>工作台</h2><span class="view-sub">城市道路工程运行态势</span></div>
      <div class="quick-actions">
        <button class="qa pressable" @click="currentModule = 'projects'">＋ 新建项目</button>
        <button class="qa pressable" @click="currentModule = 'risk'">冲突识别</button>
        <button class="qa pressable" @click="currentModule = 'review'">审核任务</button>
      </div>
    </div>

    <section class="kpis">
      <div v-for="k in dataCards" :key="k.label" class="kpi card">
        <div class="kpi-value" :style="{ color: k.color }">{{ k.value ?? '—' }}</div>
        <div class="kpi-label">{{ k.label }}</div>
      </div>
    </section>

    <section class="row">
      <div class="card panel trend">
        <div class="card-title">风险趋势（近 30 天）</div>
        <div ref="trendChart" class="chart"></div>
      </div>
      <div class="card panel risk">
        <div class="card-title">风险统计</div>
        <div class="risk-list">
          <div v-for="r in riskCards" :key="r.label" class="risk-item">
            <span class="risk-dot" :style="{ background: r.color }"></span>
            <span class="risk-name">{{ r.label }}</span>
            <b>{{ r.value }}</b>
          </div>
        </div>
      </div>
    </section>

    <section class="row">
      <div class="card panel todo">
        <div class="card-title">待办事项</div>
        <div class="todo-list">
          <div class="todo-item"><span class="t-tag" style="background:#eff6ff;color:#2563eb">审</span><span>待审核项目</span><b>{{ todos.pendingReview }}</b></div>
          <div class="todo-item"><span class="t-tag" style="background:#fef2f2;color:#dc2626">冲</span><span>待处理冲突</span><b>{{ todos.pendingConflicts }}</b></div>
          <div class="todo-item"><span class="t-tag" style="background:#f0fdf4;color:#16a34a">验</span><span>待验收工程</span><b>{{ todos.pendingAcceptance }}</b></div>
        </div>
      </div>
      <div class="card panel activity">
        <div class="card-title">项目动态</div>
        <div class="act-list">
          <div v-for="(a, i) in activities" :key="i" class="act-row">
            <span class="act-dot" :style="{ background: activityColor(a.operation_type) }"></span>
            <span class="act-text">{{ a.operator }} {{ activityText(a.operation_type) }} {{ a.target_table }} #{{ a.target_id }}</span>
            <span class="act-time">{{ fmtTime(a.operation_time) }}</span>
          </div>
          <div v-if="!activities.length" class="empty">暂无动态</div>
        </div>
      </div>
    </section>
  </div>
</template>

<script setup>
import { ref, computed, onMounted, nextTick } from 'vue'
import * as echarts from 'echarts'
import api from '../api'
import { currentModule } from '../store'
import { statusText } from '../utils'

const dashboard = ref(null)
let chart = null

const dataCards = computed(() => {
  const d = dashboard.value?.dataStats || {}
  return [
    { label: '项目总数', value: d.totalProjects, color: '#2563eb' },
    { label: '施工中', value: d.inConstruction, color: '#16a34a' },
    { label: '待审批', value: d.pendingApproval, color: '#d97706' },
    { label: '待处理冲突', value: d.pendingConflicts, color: '#dc2626' },
  ]
})
const riskCards = computed(() => {
  const r = dashboard.value?.riskStats || {}
  return [
    { label: '管线冲突', value: r.pipeline, color: '#ef4444' },
    { label: '项目冲突', value: r.project, color: '#8b5cf6' },
    { label: '交通影响', value: r.traffic, color: '#2563eb' },
    { label: '敏感场所', value: r.sensitive, color: '#0d9488' },
  ]
})
const todos = computed(() => dashboard.value?.todos || {})
const activities = computed(() => dashboard.value?.recentActivities || [])

const activityText = t => ({ INSERT: '新建', UPDATE: '修改', APPROVE: '审批', REVIEW: '审核' }[t] || t)
const activityColor = t => ({ INSERT: '#2563eb', UPDATE: '#d97706', APPROVE: '#16a34a', REVIEW: '#8b5cf6' }[t] || '#9ca3af')
const fmtTime = s => (s || '').slice(5, 16)

onMounted(load)

async function load() {
  const { data } = await api.get('/dashboard')
  dashboard.value = data
  nextTick(renderChart)
}

function renderChart() {
  const el = document.querySelector('.trend .chart')
  if (!el) return
  if (!chart) chart = echarts.init(el)
  const trend = dashboard.value?.conflictTrend || []
  chart.setOption({
    grid: { left: 30, right: 16, top: 20, bottom: 24 },
    tooltip: { trigger: 'axis' },
    xAxis: { type: 'category', data: trend.map(t => t.day), axisLine: { lineStyle: { color: '#e5e7eb' } }, axisLabel: { color: '#9ca3af' } },
    yAxis: { type: 'value', minInterval: 1, splitLine: { lineStyle: { color: '#f3f4f6' } }, axisLabel: { color: '#9ca3af' } },
    series: [{
      type: 'line', data: trend.map(t => Number(t.cnt)), smooth: true, symbol: 'circle', symbolSize: 7,
      lineStyle: { color: '#2563eb', width: 2 }, itemStyle: { color: '#2563eb' },
      areaStyle: { color: 'rgba(37,99,235,0.08)' }
    }]
  }, true)
}
</script>

<style scoped>
.view { height: 100%; display: flex; flex-direction: column; gap: 16px; overflow-y: auto; }
.view-head { display: flex; justify-content: space-between; align-items: center; }
.view-head h2 { margin: 0; font-size: 20px; }
.view-sub { color: var(--text-3); font-size: 12px; }
.quick-actions { display: flex; gap: 8px; }
.qa { border: 1px solid var(--border); background: var(--surface); border-radius: 8px; padding: 7px 14px; cursor: pointer; font-size: 12px; color: var(--text-2); transition: transform 160ms var(--ease-out), border-color 150ms; }
.qa:first-child { background: var(--accent); border-color: var(--accent); color: #fff; }
.qa:hover { border-color: var(--border-strong); }
.qa:active { transform: scale(0.97); }
.kpis { display: grid; grid-template-columns: repeat(4, 1fr); gap: 14px; }
.kpi { padding: 18px; }
.kpi-value { font-size: 28px; font-weight: 700; letter-spacing: -0.5px; }
.kpi-label { color: var(--text-2); font-size: 12px; margin-top: 2px; }
.row { display: grid; grid-template-columns: 1.4fr 1fr; gap: 14px; }
.panel { padding: 18px; }
.card-title { font-weight: 600; font-size: 14px; margin-bottom: 12px; }
.chart { height: 220px; }
.risk-list { display: flex; flex-direction: column; gap: 14px; }
.risk-item { display: flex; align-items: center; gap: 10px; font-size: 14px; }
.risk-dot { width: 9px; height: 9px; border-radius: 50%; }
.risk-name { flex: 1; color: var(--text-2); }
.risk-item b { font-size: 18px; }
.todo-list { display: flex; flex-direction: column; gap: 12px; }
.todo-item { display: flex; align-items: center; gap: 10px; font-size: 14px; }
.todo-item span { flex: 1; color: var(--text-2); }
.todo-item b { font-size: 18px; }
.t-tag { width: 22px; height: 22px; border-radius: 6px; display: flex; align-items: center; justify-content: center; font-size: 12px; flex: 0 0 auto !important; }
.act-list { display: flex; flex-direction: column; gap: 12px; }
.act-row { display: flex; align-items: center; gap: 8px; font-size: 13px; }
.act-dot { width: 7px; height: 7px; border-radius: 50%; flex-shrink: 0; }
.act-text { flex: 1; color: var(--text-2); min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.act-time { color: var(--text-3); font-size: 11px; }
.empty { color: var(--text-3); font-size: 12px; text-align: center; padding: 20px 0; }
</style>
