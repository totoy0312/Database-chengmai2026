<template>
  <div class="view">
    <!-- 列表 -->
    <template v-if="!selectedProjectId">
      <div class="view-head">
        <div><h2>项目管理</h2><span class="view-sub">全部道路工程及其状态</span></div>
        <button class="new-btn pressable" @click="openApply">＋ 新建项目</button>
      </div>
      <div class="filters card">
        <el-input v-model="keyword" placeholder="搜索项目名称 / 编号" clearable style="width:260px" />
        <el-select v-model="statusFilter" placeholder="状态筛选" clearable style="width:150px">
          <el-option v-for="(t, s) in statusOptions" :key="s" :label="t" :value="s" />
        </el-select>
      </div>
      <div class="card table-card">
        <el-table :data="filtered" @row-click="openDetail" style="width:100%" :header-cell-style="{ background: '#f8f9fb', color: '#6b7280' }">
          <el-table-column prop="project_name" label="项目名称" min-width="200" />
          <el-table-column prop="project_no" label="编号" width="130" />
          <el-table-column prop="applicant_unit" label="施工单位" min-width="150" />
          <el-table-column label="计划工期" width="200">
            <template #default="{ row }">{{ fmtDate(row.planned_start) }} ~ {{ fmtDate(row.planned_end) }}</template>
          </el-table-column>
          <el-table-column label="状态" width="100">
            <template #default="{ row }"><el-tag size="small" :type="statusTag(row.status)">{{ statusText(row.status) }}</el-tag></template>
          </el-table-column>
          <el-table-column label="风险" width="80" align="center">
            <template #default="{ row }"><span :style="{ color: row.risk_count > 0 ? '#dc2626' : '#9ca3af', fontWeight: 600 }">{{ row.risk_count }}</span></template>
          </el-table-column>
          <el-table-column label="操作" width="90">
            <template #default="{ row }"><el-button link type="primary" @click.stop="openDetail(row)">详情</el-button></template>
          </el-table-column>
        </el-table>
      </div>
    </template>

    <!-- 详情 -->
    <template v-else>
      <div class="view-head">
        <div style="display:flex;align-items:center;gap:10px">
          <button class="back pressable" @click="selectedProjectId = null">← 返回</button>
          <h2>{{ detail?.project?.project_name }}</h2>
          <el-tag v-if="detail" size="small" :type="statusTag(detail.project.status)">{{ statusText(detail.project.status) }}</el-tag>
        </div>
        <div style="display:flex;gap:8px">
          <el-button size="small" @click="openPlanChange">计划变更</el-button>
          <el-button size="small" type="warning" @click="submitRestoration">提交完工</el-button>
          <el-button size="small" type="success" @click="acceptProject">验收通过</el-button>
        </div>
      </div>

      <div class="detail-grid">
        <div class="card panel">
          <div class="card-title">基本信息</div>
          <el-descriptions :column="2" size="small">
            <el-descriptions-item label="项目编号">{{ detail?.project?.project_no }}</el-descriptions-item>
            <el-descriptions-item label="施工单位">{{ detail?.project?.applicant_unit }}</el-descriptions-item>
            <el-descriptions-item label="工程类型">{{ detail?.project?.project_type }}</el-descriptions-item>
            <el-descriptions-item label="地点">{{ detail?.project?.location_desc }}</el-descriptions-item>
            <el-descriptions-item label="计划开始">{{ fmtDate(detail?.project?.planned_start) }}</el-descriptions-item>
            <el-descriptions-item label="计划结束">{{ fmtDate(detail?.project?.planned_end) }}</el-descriptions-item>
          </el-descriptions>
        </div>

        <div class="card panel">
          <div class="card-title">项目进度</div>
          <el-timeline style="padding-left:4px">
            <el-timeline-item v-for="s in timeline" :key="s.order" :type="s.done ? 'success' : 'info'" :color="s.done ? '#16a34a' : '#e5e7eb'">
              <div class="tl-name" :style="{ color: s.done ? '#18181b' : '#9ca3af' }">{{ s.order }}. {{ s.name }}</div>
              <div class="tl-desc">{{ s.desc }} · {{ s.done ? '已完成' : '待开始' }}</div>
            </el-timeline-item>
          </el-timeline>
        </div>

        <div class="card panel">
          <div class="card-title">关联地下管线</div>
          <div v-if="!detail?.pipelines?.length" class="empty">无</div>
          <div v-for="p in detail?.pipelines" :key="p.pipeline_id" class="pipe-row">
            <span class="pipe-dot" :style="{ background: pipelineColor(p.pipeline_type) }"></span>
            <span class="pipe-name">{{ p.pipeline_code }}</span>
            <span class="pipe-meta">{{ p.pipeline_type }} · 埋深 {{ p.depth_m ?? '?' }}m · {{ p.owner_unit }}</span>
          </div>
        </div>

        <div class="card panel">
          <div class="card-title">风险识别结果</div>
          <div v-if="!detail?.conflicts?.length" class="empty">无风险</div>
          <div v-for="c in detail?.conflicts" :key="c.conflict_id" class="conf-row">
            <span class="conf-badge" :style="{ background: typeColor(c.type_code) }">{{ c.type_code }}</span>
            <span class="conf-name">{{ c.type_name }}</span>
            <el-tag size="small" :type="c.status === 'open' ? 'danger' : c.status === 'processing' ? 'warning' : 'success'">{{ c.status }}</el-tag>
          </div>
        </div>

        <div class="card panel">
          <div class="card-title">审核与审批</div>
          <div v-for="r in detail?.reviews" :key="r.review_id" class="rev-row">
            <span class="rev-unit">{{ r.review_unit }}</span>
            <el-tag size="small" :type="r.conclusion === 'approved' ? 'success' : 'warning'">{{ r.conclusion }}</el-tag>
            <span class="rev-opinion">{{ r.opinion }}</span>
          </div>
          <div v-for="a in detail?.approvals" :key="a.approval_id" class="rev-row">
            <span class="rev-unit">住建委审批</span>
            <el-tag size="small" type="success">{{ a.approval_result }}</el-tag>
            <span class="rev-opinion">{{ a.approval_basis }}</span>
          </div>
        </div>

        <div class="card panel">
          <div class="card-title">施工计划变更历史</div>
          <div v-if="!detail?.planChanges?.length" class="empty">无变更</div>
          <div v-for="c in detail?.planChanges" :key="c.change_id" class="rev-row">
            <span class="rev-opinion">{{ fmtDate(c.original_start) }}~{{ fmtDate(c.original_end) }} → {{ fmtDate(c.new_start) }}~{{ fmtDate(c.new_end) }}</span>
            <el-tag size="small" type="warning">需重新识别</el-tag>
          </div>
        </div>
      </div>
    </template>

    <!-- 项目申报：6 步 -->
    <el-dialog v-model="applyDialog" title="项目申报" width="640px">
      <el-steps :active="step" finish-status="success" align-center style="margin-bottom:24px">
        <el-step title="基本信息" /><el-step title="施工区域" /><el-step title="施工时间" /><el-step title="关联管线" /><el-step title="上传方案" /><el-step title="提交" />
      </el-steps>
      <div v-if="step === 0" class="step-body">
        <el-form label-width="90px">
          <el-form-item label="项目名称"><el-input v-model="apply.project_name" placeholder="如：XX 道路改造工程" /></el-form-item>
          <el-form-item label="工程类型">
            <el-select v-model="apply.project_type" style="width:100%"><el-option v-for="t in types" :key="t" :label="t" :value="t" /></el-select>
          </el-form-item>
          <el-form-item label="地点"><el-input v-model="apply.location_desc" placeholder="路段描述" /></el-form-item>
        </el-form>
      </div>
      <div v-else-if="step === 1" class="step-body">
        <p class="hint">输入施工区中心点经纬度（系统自动生成约 300m 见方的施工区）</p>
        <el-form label-width="90px">
          <el-form-item label="经度"><el-input v-model="apply.lng" placeholder="106.56" /></el-form-item>
          <el-form-item label="纬度"><el-input v-model="apply.lat" placeholder="29.55" /></el-form-item>
        </el-form>
      </div>
      <div v-else-if="step === 2" class="step-body">
        <el-form label-width="90px">
          <el-form-item label="开始时间"><el-date-picker v-model="apply.planned_start" type="datetime" value-format="YYYY-MM-DD HH:mm:ss" style="width:100%" /></el-form-item>
          <el-form-item label="结束时间"><el-date-picker v-model="apply.planned_end" type="datetime" value-format="YYYY-MM-DD HH:mm:ss" style="width:100%" /></el-form-item>
        </el-form>
      </div>
      <div v-else-if="step === 3" class="step-body">
        <el-form label-width="90px">
          <el-form-item label="关联管线">
            <el-select v-model="apply.pipeline_ids" multiple style="width:100%" placeholder="选择可能涉及的管线">
              <el-option v-for="p in pipelines" :key="p.id" :label="`${p.type} · ${p.name}`" :value="p.id" />
            </el-select>
          </el-form-item>
        </el-form>
      </div>
      <div v-else-if="step === 4" class="step-body">
        <el-upload drag action="#" :auto-upload="false" :on-change="onFile" :limit="1">
          <el-icon><Upload /></el-icon>
          <div class="el-upload__text">拖拽施工方案到此处，或<em>点击上传</em></div>
        </el-upload>
      </div>
      <div v-else class="step-body">
        <el-descriptions :column="1" border size="small">
          <el-descriptions-item label="项目名称">{{ apply.project_name }}</el-descriptions-item>
          <el-descriptions-item label="工程类型">{{ apply.project_type }}</el-descriptions-item>
          <el-descriptions-item label="施工时间">{{ apply.planned_start }} ~ {{ apply.planned_end }}</el-descriptions-item>
          <el-descriptions-item label="关联管线">{{ apply.pipeline_ids?.length || 0 }} 条</el-descriptions-item>
        </el-descriptions>
      </div>
      <template #footer>
        <el-button @click="step > 0 ? step-- : applyDialog = false">{{ step > 0 ? '上一步' : '取消' }}</el-button>
        <el-button type="primary" :loading="applying" @click="step < 5 ? step++ : submitApply()">{{ step < 5 ? '下一步' : '提交申报' }}</el-button>
      </template>
    </el-dialog>

    <!-- 计划变更 -->
    <el-dialog v-model="changeDialog" title="施工计划变更" width="440px">
      <el-form label-width="90px">
        <el-form-item label="新开始时间"><el-date-picker v-model="change.new_start" type="datetime" value-format="YYYY-MM-DD HH:mm:ss" style="width:100%" /></el-form-item>
        <el-form-item label="新结束时间"><el-date-picker v-model="change.new_end" type="datetime" value-format="YYYY-MM-DD HH:mm:ss" style="width:100%" /></el-form-item>
        <el-form-item label="变更原因"><el-input v-model="change.reason" type="textarea" /></el-form-item>
      </el-form>
      <template #footer>
        <el-button @click="changeDialog = false">取消</el-button>
        <el-button type="primary" @click="submitPlanChange">提交变更</el-button>
      </template>
    </el-dialog>
  </div>
</template>

<script setup>
import { ref, computed, watch, reactive } from 'vue'
import { ElMessage } from 'element-plus'
import api from '../api'
import { selectedProjectId } from '../store'
import { statusText, statusTag, fmtDate, pipelineColor } from '../utils'

const projects = ref([])
const keyword = ref('')
const statusFilter = ref('')
const detail = ref(null)
const timeline = ref([])

const applyDialog = ref(false)
const step = ref(0)
const applying = ref(false)
const apply = reactive({ project_name: '', project_type: '占道开挖', location_desc: '', lng: '106.56', lat: '29.55', planned_start: '', planned_end: '', pipeline_ids: [] })
const pipelines = ref([])
const types = ['新建', '拓宽', '铺设', '翻修', '维修', '占道开挖']

const changeDialog = ref(false)
const change = reactive({ new_start: '', new_end: '', reason: '' })

const statusOptions = { draft: '草稿', submitted: '已提交', under_review: '审核中', approved: '已批准', rejected: '驳回', in_construction: '施工中', completed: '已完成', accepted: '已验收' }
const typeColor = c => ({ C1: '#ef4444', C2: '#f59e0b', C3: '#8b5cf6', C4: '#2563eb', C5: '#0d9488', C6: '#db2777' }[c] || '#9ca3af')

const filtered = computed(() => projects.value.filter(p => {
  const kw = keyword.value.toLowerCase()
  return (!kw || p.project_name.toLowerCase().includes(kw) || p.project_no.toLowerCase().includes(kw)) &&
         (!statusFilter.value || p.status === statusFilter.value)
}))

watch(selectedProjectId, (id) => { if (id) loadDetail(id) }, { immediate: true })

async function loadProjects() { const { data } = await api.get('/projects'); projects.value = data }
async function loadDetail(id) {
  const { data } = await api.get(`/projects/${id}`)
  detail.value = data
  const { data: tl } = await api.get(`/projects/${id}/timeline`)
  timeline.value = tl
}
function openDetail(row) { selectedProjectId.value = row.project_id }

async function openApply() {
  applyDialog.value = true
  step.value = 0
  const { data } = await api.get('/map/features')
  pipelines.value = (data.features || []).filter(f => f.properties.layer === 'pipeline').map(f => ({ id: f.properties.id, name: f.properties.name, type: f.properties.type }))
}
function onFile() {}
async function submitApply() {
  applying.value = true
  try {
    await api.post('/projects', apply)
    ElMessage.success('申报成功')
    applyDialog.value = false
    loadProjects()
  } catch (e) { ElMessage.error('申报失败') } finally { applying.value = false }
}

function openPlanChange() { changeDialog.value = true; change.new_start = detail.value.project.planned_start; change.new_end = detail.value.project.planned_end; change.reason = '' }
async function submitPlanChange() {
  await api.post(`/projects/${selectedProjectId.value}/plan-change`, change)
  ElMessage.success('计划已变更，需重新识别冲突')
  changeDialog.value = false
  loadDetail(selectedProjectId.value)
}
async function submitRestoration() {
  await api.post(`/projects/${selectedProjectId.value}/restoration`, { restore_desc: '路面恢复完毕' })
  ElMessage.success('完工申请已提交')
  loadDetail(selectedProjectId.value)
}
async function acceptProject() {
  await api.post(`/projects/${selectedProjectId.value}/accept`, { accept_conclusion: 'passed' })
  ElMessage.success('验收通过')
  loadDetail(selectedProjectId.value)
}

loadProjects()
</script>

<style scoped>
.view { height: 100%; display: flex; flex-direction: column; gap: 16px; overflow-y: auto; }
.view-head { display: flex; justify-content: space-between; align-items: center; }
.view-head h2 { margin: 0; font-size: 20px; }
.view-sub { color: var(--text-3); font-size: 12px; }
.new-btn { background: var(--accent); color: #fff; border: none; border-radius: 8px; padding: 8px 16px; cursor: pointer; font-size: 13px; transition: transform 160ms var(--ease-out); }
.new-btn:active { transform: scale(0.97); }
.filters { padding: 14px 16px; display: flex; gap: 12px; align-items: center; }
.table-card { padding: 6px; }
.card-title { font-weight: 600; font-size: 14px; margin-bottom: 12px; }
.back { border: 1px solid var(--border); background: var(--surface); border-radius: 7px; padding: 5px 12px; cursor: pointer; font-size: 12px; color: var(--text-2); }
.back:active { transform: scale(0.97); }
.detail-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; }
.panel { padding: 18px; }
.tl-name { font-size: 13px; font-weight: 600; }
.tl-desc { font-size: 12px; color: var(--text-3); }
.pipe-row { display: flex; align-items: center; gap: 8px; padding: 7px 0; border-bottom: 1px solid #f3f4f6; font-size: 13px; }
.pipe-row:last-child { border-bottom: none; }
.pipe-dot { width: 9px; height: 9px; border-radius: 50%; flex-shrink: 0; }
.pipe-name { font-weight: 600; }
.pipe-meta { color: var(--text-2); flex: 1; }
.conf-row { display: flex; align-items: center; gap: 8px; padding: 7px 0; border-bottom: 1px solid #f3f4f6; font-size: 13px; }
.conf-row:last-child { border-bottom: none; }
.conf-badge { width: 28px; height: 20px; border-radius: 6px; color: #fff; font-size: 11px; font-weight: 700; display: flex; align-items: center; justify-content: center; }
.conf-name { flex: 1; }
.rev-row { display: flex; align-items: center; gap: 8px; padding: 7px 0; border-bottom: 1px solid #f3f4f6; font-size: 13px; }
.rev-row:last-child { border-bottom: none; }
.rev-unit { font-weight: 500; min-width: 90px; }
.rev-opinion { color: var(--text-2); flex: 1; }
.empty { color: var(--text-3); font-size: 12px; padding: 8px 0; }
.step-body { min-height: 180px; }
.hint { color: var(--text-3); font-size: 12px; margin: 0 0 12px; }
</style>
