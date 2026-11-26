<template>
  <div class="view">
    <div class="view-head"><div><h2>协同审批</h2><span class="view-sub">我的待办与审核任务</span></div></div>

    <section class="cards">
      <div class="card panel">
        <div class="card-title">待审批工程</div>
        <div v-if="!todo.pendingApprovals?.length" class="empty">暂无待审批工程</div>
        <div v-for="p in todo.pendingApprovals" :key="p.project_id" class="task">
          <div class="task-main">
            <div class="task-name">{{ p.project_name }}</div>
            <div class="task-sub">{{ p.project_no }} · {{ fmtDate(p.planned_start) }} ~ {{ fmtDate(p.planned_end) }}</div>
          </div>
          <el-tag size="small" type="warning">{{ statusText(p.status) }}</el-tag>
          <el-button size="small" type="primary" @click="approve(p.project_id)">审批</el-button>
        </div>
      </div>

      <div class="card panel">
        <div class="card-title">管线权属审核</div>
        <div v-if="!todo.pipelineReviews?.length" class="empty">暂无待审核任务</div>
        <div v-for="r in todo.pipelineReviews" :key="r.review_id" class="task">
          <div class="task-main">
            <div class="task-name">{{ r.pipeline_type }} · {{ r.pipeline_code }}</div>
            <div class="task-sub">{{ r.project_name }}（{{ r.project_no }}）</div>
          </div>
          <el-button size="small" type="primary" @click="openReview(r)">审核</el-button>
        </div>
      </div>
    </section>

    <el-dialog v-model="reviewDialog" title="管线审核" width="480px">
      <div class="dlg-sub">{{ currentReview?.project_name }} · {{ currentReview?.pipeline_type }} {{ currentReview?.pipeline_code }}</div>
      <el-radio-group v-model="form.conclusion" style="margin: 16px 0">
        <el-radio value="approved">审核通过</el-radio>
        <el-radio value="supplement">要求修改施工方案</el-radio>
        <el-radio value="rejected">审核不通过</el-radio>
      </el-radio-group>
      <el-input v-model="form.opinion" type="textarea" :rows="3" placeholder="审核意见" />
      <template #footer>
        <el-button @click="reviewDialog = false">取消</el-button>
        <el-button type="primary" :loading="submitting" @click="submitReview">提交审核</el-button>
      </template>
    </el-dialog>
  </div>
</template>

<script setup>
import { ref, reactive, onMounted } from 'vue'
import { ElMessage } from 'element-plus'
import api from '../api'
import { statusText, fmtDate } from '../utils'

const todo = ref({})
const reviewDialog = ref(false)
const currentReview = ref(null)
const submitting = ref(false)
const form = reactive({ conclusion: 'approved', opinion: '' })

onMounted(load)

async function load() { const { data } = await api.get('/reviews/todo'); todo.value = data }

async function approve(projectId) {
  try {
    await api.post(`/approval/${projectId}`)
    ElMessage.success('审批通过')
    load()
  } catch (e) {
    ElMessage.error(e.response?.data?.error || '审批失败（可能存在未关闭冲突）')
  }
}

function openReview(r) { currentReview.value = r; form.conclusion = 'approved'; form.opinion = ''; reviewDialog.value = true }

async function submitReview() {
  submitting.value = true
  try {
    await api.post(`/reviews/${currentReview.value.review_id}/submit`, { conclusion: form.conclusion, opinion: form.opinion })
    ElMessage.success('审核已提交')
    reviewDialog.value = false
    load()
  } catch (e) {
    ElMessage.error('提交失败')
  } finally {
    submitting.value = false
  }
}
</script>

<style scoped>
.view { height: 100%; display: flex; flex-direction: column; gap: 16px; overflow-y: auto; }
.view-head h2 { margin: 0; font-size: 20px; }
.view-sub { color: var(--text-3); font-size: 12px; }
.cards { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; }
.panel { padding: 18px; }
.card-title { font-weight: 600; font-size: 14px; margin-bottom: 12px; }
.task { display: flex; align-items: center; gap: 10px; padding: 10px 0; border-bottom: 1px solid #f3f4f6; }
.task:last-child { border-bottom: none; }
.task-main { flex: 1; min-width: 0; }
.task-name { font-size: 13px; font-weight: 600; }
.task-sub { font-size: 12px; color: var(--text-3); margin-top: 2px; }
.empty { color: var(--text-3); font-size: 13px; padding: 16px 0; text-align: center; }
.dlg-sub { color: var(--text-2); font-size: 13px; }
</style>
