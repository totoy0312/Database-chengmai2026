<template>
  <div class="view map-view">
    <div class="map-panel card">
      <div id="map"></div>
      <div class="layer-panel">
        <div class="lp-title">图层控制</div>
        <label v-for="l in layerList" :key="l.key" class="lp-item">
          <input type="checkbox" v-model="layers[l.key]" @change="renderLayers" />
          <i :style="{ background: l.color }"></i>{{ l.label }}
        </label>
      </div>
      <div class="legend">
        <div class="lg-title">图例</div>
        <div><i style="background:#94a3b8"></i>道路</div>
        <div><i style="background:#ef4444"></i>管线</div>
        <div><i style="background:#f59e0b"></i>施工区</div>
        <div><i style="background:#8b5cf6"></i>敏感场所</div>
        <div><i style="background:#10b981"></i>交通设施</div>
        <div class="lg-hl"><i style="background:#dc2626;height:4px"></i>冲突高亮</div>
      </div>
    </div>

    <div class="side-panel">
      <div class="card panel">
        <div class="card-title">冲突识别</div>
        <el-select v-model="selectedId" placeholder="选择工程" style="width:100%" @change="onSelect">
          <el-option v-for="p in projects" :key="p.project_id" :value="p.project_id" :label="p.project_name" />
        </el-select>
        <button class="detect pressable" :disabled="!selectedId" @click="detect">开始冲突识别</button>
      </div>

      <div v-if="conflicts" class="card panel">
        <div class="card-title-row"><span class="card-title">识别结果</span><span class="total" :style="{ color: totalCount ? '#dc2626' : '#16a34a' }">{{ totalCount }} 项风险</span></div>
        <div v-for="(items, key) in conflicts" :key="key" class="cgroup">
          <div class="cgroup-head">
            <span class="cgroup-name">{{ conflictMeta[key]?.label || key }}</span>
            <span class="cgroup-count" :style="{ background: items.length ? conflictMeta[key].color : '#e5e7eb', color: items.length ? '#fff' : '#9ca3af' }">{{ items.length }}</span>
          </div>
          <div v-if="!items.length" class="cgroup-empty">无冲突</div>
          <div v-for="(row, i) in items" :key="i" class="crow">
            <div class="crow-label">{{ conflictLabel(row) }}</div>
            <div class="crow-detail">{{ conflictDetail(row) }}</div>
          </div>
        </div>
      </div>

      <div v-if="records.length" class="card panel">
        <div class="card-title">已记录风险（点击看详情）</div>
        <div v-for="c in records" :key="c.conflict_id" class="rec-row pressable" @click="openRisk(c.conflict_id)">
          <span class="conf-badge" :style="{ background: typeColor(c.type_code) }">{{ c.type_code }}</span>
          <span class="rec-name">{{ c.type_name }}</span>
          <el-tag size="small" :type="c.status === 'open' ? 'danger' : c.status === 'processing' ? 'warning' : 'success'">{{ c.status }}</el-tag>
        </div>
      </div>
    </div>

    <el-drawer v-model="riskDrawer" title="风险详情" size="420px">
      <div v-if="riskDetail">
        <el-descriptions :column="1" size="small" border>
          <el-descriptions-item label="冲突编号">{{ riskDetail.conflict?.conflict_id }}</el-descriptions-item>
          <el-descriptions-item label="所属项目">{{ riskDetail.conflict?.project_name }}</el-descriptions-item>
          <el-descriptions-item label="冲突类型">{{ riskDetail.conflict?.type_name }}</el-descriptions-item>
          <el-descriptions-item label="状态">{{ riskDetail.conflict?.status }}</el-descriptions-item>
          <el-descriptions-item label="发现时间">{{ riskDetail.conflict?.detected_at }}</el-descriptions-item>
        </el-descriptions>

        <div class="risk-sec-title">判断依据（规则版本）</div>
        <div v-for="a in riskDetail.assessments" :key="a.assessment_id" class="risk-card">
          <div class="risk-card-row"><b>{{ a.rule_name }}</b> <span class="ver">v{{ a.version_no }}</span></div>
          <div class="risk-card-sub">结果：{{ a.result }}<span v-if="a.threshold_value != null"> · 阈值 {{ a.threshold_value }}{{ a.threshold_unit }}</span></div>
          <div class="risk-card-sub">依据：{{ a.reason }}</div>
          <div class="risk-card-sub">处理建议：{{ a.handling || '—' }}</div>
        </div>

        <div class="risk-sec-title">处置记录</div>
        <div v-for="r in riskDetail.resolutions" :key="r.resolution_id" class="risk-card">
          <div class="risk-card-row"><b>{{ r.responsible_unit }}</b></div>
          <div class="risk-card-sub">措施：{{ r.measure }}</div>
          <div class="risk-card-sub">复核：{{ r.review_conclusion || '待复核' }}</div>
        </div>
        <div v-if="!riskDetail.resolutions?.length" class="cgroup-empty">暂无处置记录</div>
      </div>
    </el-drawer>
  </div>
</template>

<script setup>
import { ref, reactive, computed, onMounted, nextTick } from 'vue'
import L from 'leaflet'
import api from '../api'
import { conflictMeta } from '../utils'

const projects = ref([])
const selectedId = ref(null)
const conflicts = ref(null)
const records = ref([])
const riskDrawer = ref(false)
const riskDetail = ref(null)

let map = null, layerGroup = null, features = [], conflictNames = new Set()

const layers = reactive({ road: true, pipeline: true, workzone: true, sensitive: true, facility: true })
const layerList = [
  { key: 'road', label: '道路区段', color: '#94a3b8' },
  { key: 'pipeline', label: '地下管线', color: '#ef4444' },
  { key: 'workzone', label: '施工区域', color: '#f59e0b' },
  { key: 'sensitive', label: '敏感场所', color: '#8b5cf6' },
  { key: 'facility', label: '交通设施', color: '#10b981' },
]

const typeColor = c => ({ C1: '#ef4444', C2: '#f59e0b', C3: '#8b5cf6', C4: '#2563eb', C5: '#0d9488', C6: '#db2777' }[c] || '#9ca3af')
const pipelineColor = t => ({ 燃气: '#ef4444', 供水: '#0ea5e9', 电力: '#f59e0b' }[t] || '#ef4444')
const totalCount = computed(() => conflicts.value ? Object.values(conflicts.value).reduce((s, arr) => s + arr.length, 0) : 0)

onMounted(() => { initMap(); loadProjects() })

function initMap() {
  map = L.map('map').setView([29.55, 106.56], 15)
  L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', { attribution: '© OpenStreetMap', maxZoom: 19 }).addTo(map)
  layerGroup = L.layerGroup().addTo(map)
  loadFeatures()
  setTimeout(() => map.invalidateSize(), 100)
}

async function loadFeatures() {
  const { data } = await api.get('/map/features')
  features = data.features || []
  renderLayers()
}

function renderLayers() {
  layerGroup.clearLayers()
  const fc = { type: 'FeatureCollection', features: features.filter(f => layers[f.properties.layer]) }
  L.geoJSON(fc, {
    style: styleFor,
    pointToLayer,
    onEachFeature: (f, l) => {
      const p = f.properties
      l.bindPopup(`<b>${p.kind} · ${p.name || p.id}</b>${p.type ? `<br>类型：${p.type}` : ''}`)
    }
  }).addTo(layerGroup)
}

function styleFor(f) {
  const p = f.properties
  const hit = conflictNames.has(p.name)
  const isZone = p.layer === 'workzone' && p.projectId === selectedId.value
  if (p.layer === 'road') return { color: hit ? '#dc2626' : '#94a3b8', weight: hit ? 5 : 3 }
  if (p.layer === 'pipeline') return { color: hit ? '#dc2626' : pipelineColor(p.type), weight: hit ? 5 : 3, dashArray: hit ? null : '5 5' }
  if (p.layer === 'workzone') return { color: isZone ? '#2563eb' : '#f59e0b', weight: isZone ? 3 : 2, fillColor: isZone ? '#2563eb' : '#f59e0b', fillOpacity: 0.28 }
  return {}
}
function pointToLayer(f, latlng) {
  const p = f.properties
  const hit = conflictNames.has(p.name)
  const base = p.layer === 'sensitive' ? '#8b5cf6' : '#10b981'
  return L.circleMarker(latlng, { radius: hit ? 9 : 7, color: hit ? '#dc2626' : base, weight: 2, fillColor: hit ? '#dc2626' : base, fillOpacity: 0.85 })
}

async function loadProjects() { const { data } = await api.get('/projects'); projects.value = data }

async function onSelect() { conflicts.value = null; records.value = []; renderLayers() }

async function detect() {
  if (!selectedId.value) return
  const { data } = await api.get(`/conflicts/${selectedId.value}`)
  conflicts.value = data
  conflictNames = new Set()
  ;['c1_空间冲突', 'c2_安全距离'].forEach(k => (data[k] || []).forEach(r => r.pipeline_code && conflictNames.add(r.pipeline_code)))
  ;['c4_交通影响', 'c5_敏感场所', 'c6_重复开挖'].forEach(k => (data[k] || []).forEach(r => r.obj && conflictNames.add(r.obj)))
  renderLayers()
  const detail = await api.get(`/projects/${selectedId.value}`)
  records.value = detail.data.conflicts || []
}

async function openRisk(id) {
  const { data } = await api.get(`/conflicts/record/${id}`)
  riskDetail.value = data
  riskDrawer.value = true
}

function conflictLabel(row) {
  if (row.pipeline_code) return `${row.pipeline_type || '管线'} · ${row.pipeline_code}`
  if (row.obj) return row.obj
  if (row.proj_a && row.proj_b) return `${row.proj_a} ↔ ${row.proj_b}`
  return '—'
}
function conflictDetail(row) {
  const parts = []
  if (row.dist_m != null) parts.push(`距离 ${row.dist_m}m / 阈值 ${row.threshold_m}m`)
  if (row.zone_name) parts.push(row.zone_name)
  if (row.detail) parts.push(row.detail)
  if (row.restored_at) parts.push(`已恢复 ${row.restored_at.slice(0, 10)}`)
  return parts.join(' · ')
}
</script>

<style scoped>
.view { height: 100%; display: flex; gap: 14px; overflow: hidden; }
.map-view { flex-direction: row; }
.map-panel { flex: 1; position: relative; overflow: hidden; }
#map { position: absolute; inset: 0; }
.layer-panel { position: absolute; left: 12px; top: 12px; background: rgba(255,255,255,.94); padding: 12px 14px; border-radius: 10px; border: 1px solid var(--border); z-index: 1000; box-shadow: 0 2px 8px rgba(0,0,0,.06); }
.lp-title { font-weight: 600; font-size: 12px; margin-bottom: 8px; }
.lp-item { display: flex; align-items: center; gap: 6px; font-size: 12px; color: var(--text-2); margin: 4px 0; cursor: pointer; }
.lp-item i { width: 14px; height: 3px; border-radius: 2px; display: inline-block; }
.legend { position: absolute; right: 12px; bottom: 12px; background: rgba(255,255,255,.94); padding: 12px 14px; border-radius: 10px; border: 1px solid var(--border); font-size: 12px; z-index: 1000; display: flex; flex-direction: column; gap: 6px; box-shadow: 0 2px 8px rgba(0,0,0,.06); }
.lg-title { font-weight: 600; color: var(--text); margin-bottom: 2px; }
.legend div { display: flex; align-items: center; gap: 6px; color: var(--text-2); }
.legend i { width: 16px; height: 3px; border-radius: 2px; display: inline-block; }
.lg-hl i { height: 4px; }
.side-panel { width: 340px; display: flex; flex-direction: column; gap: 12px; overflow-y: auto; flex-shrink: 0; }
.panel { padding: 16px; }
.card-title { font-weight: 600; font-size: 14px; margin-bottom: 10px; }
.card-title-row { display: flex; justify-content: space-between; align-items: center; margin-bottom: 6px; }
.card-title-row .card-title { margin-bottom: 0; }
.detect { width: 100%; margin-top: 10px; padding: 9px; border: none; border-radius: 8px; background: var(--accent); color: #fff; font-size: 13px; cursor: pointer; transition: transform 160ms var(--ease-out); }
.detect:active { transform: scale(0.97); }
.detect:disabled { opacity: .5; }
.total { font-size: 12px; font-weight: 600; }
.cgroup { padding: 7px 0; border-bottom: 1px solid #f3f4f6; }
.cgroup:last-of-type { border-bottom: none; }
.cgroup-head { display: flex; align-items: center; justify-content: space-between; margin-bottom: 3px; }
.cgroup-name { font-size: 13px; font-weight: 600; }
.cgroup-count { min-width: 20px; height: 20px; border-radius: 10px; display: flex; align-items: center; justify-content: center; font-size: 11px; padding: 0 6px; font-weight: 600; }
.cgroup-empty { color: var(--text-3); font-size: 12px; }
.crow { padding: 3px 0 3px 8px; border-left: 2px solid #e5e7eb; margin: 3px 0; }
.crow-label { font-size: 13px; font-weight: 500; }
.crow-detail { font-size: 12px; color: var(--text-2); }
.rec-row { display: flex; align-items: center; gap: 8px; padding: 7px 0; border-bottom: 1px solid #f3f4f6; cursor: pointer; font-size: 13px; }
.rec-row:hover { background: #f8f9fb; }
.rec-row:active { transform: scale(0.98); }
.conf-badge { width: 28px; height: 20px; border-radius: 6px; color: #fff; font-size: 11px; font-weight: 700; display: flex; align-items: center; justify-content: center; }
.rec-name { flex: 1; }
.risk-sec-title { font-weight: 600; font-size: 13px; margin: 16px 0 8px; }
.risk-card { background: #f8f9fb; border-radius: 8px; padding: 10px 12px; margin-bottom: 8px; }
.risk-card-row { font-size: 13px; display: flex; align-items: center; gap: 6px; }
.risk-card-row .ver { color: var(--accent); font-size: 11px; }
.risk-card-sub { font-size: 12px; color: var(--text-2); margin-top: 3px; }
</style>
