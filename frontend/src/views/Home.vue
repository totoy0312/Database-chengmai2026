<template>
  <div class="app">
    <aside class="sidebar">
      <div class="side-brand">
        <span class="brand-mark">枢</span>
        <div>
          <div class="brand-name">城脉·智枢</div>
          <div class="brand-sub">时空协同决策平台</div>
        </div>
      </div>

      <div class="search-box">
        <el-input v-model="searchQ" placeholder="全局搜索…" size="small" clearable @keyup.enter="doSearch" @clear="searchResults = null" />
        <div v-if="searchResults" class="search-results">
          <div v-if="searchResults.projects?.length" class="sr-group">
            <div class="sr-title">项目</div>
            <div v-for="p in searchResults.projects" :key="p.project_id" class="sr-item pressable" @click="goProject(p.project_id)">{{ p.project_name }}</div>
          </div>
          <div v-if="searchResults.pipelines?.length" class="sr-group">
            <div class="sr-title">管线</div>
            <div v-for="p in searchResults.pipelines" :key="p.pipeline_id" class="sr-item">{{ p.pipeline_code }} · {{ p.pipeline_type }}</div>
          </div>
          <div v-if="searchResults.roads?.length" class="sr-group">
            <div class="sr-title">道路</div>
            <div v-for="r in searchResults.roads" :key="r.segment_id" class="sr-item">{{ r.road_name }}</div>
          </div>
          <div v-if="searchResults.conflicts?.length" class="sr-group">
            <div class="sr-title">冲突</div>
            <div v-for="c in searchResults.conflicts" :key="c.conflict_id" class="sr-item">{{ c.project_name }} · {{ c.type_name }}</div>
          </div>
          <div v-if="!hasResults" class="sr-empty">无匹配结果</div>
        </div>
      </div>

      <nav class="nav">
        <button v-for="n in navs" :key="n.key" class="nav-item pressable"
                :class="{ active: currentModule === n.key }" @click="currentModule = n.key">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" v-html="n.icon"></svg>
          {{ n.label }}
        </button>
      </nav>

      <div class="side-foot">
        <div class="role-chip">{{ roleName(roles[0]) }}</div>
        <div class="side-user">{{ username }}</div>
        <button class="ghost-btn pressable" @click="logout">退出登录</button>
      </div>
    </aside>

    <main class="main">
      <component :is="views[currentModule]" :key="currentModule" />
    </main>
  </div>
</template>

<script setup>
import { ref, computed } from 'vue'
import { useRouter } from 'vue-router'
import { currentModule, selectedProjectId } from '../store'
import { roleName } from '../utils'
import api from '../api'
import DashboardView from './DashboardView.vue'
import ProjectsView from './ProjectsView.vue'
import RiskMapView from './RiskMapView.vue'
import ReviewView from './ReviewView.vue'
import SystemView from './SystemView.vue'

const router = useRouter()
const username = ref(localStorage.getItem('username') || '')
const roles = ref(JSON.parse(localStorage.getItem('roles') || '[]'))

const views = { dashboard: DashboardView, projects: ProjectsView, risk: RiskMapView, review: ReviewView, system: SystemView }

const navs = [
  { key: 'dashboard', label: '工作台', icon: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>' },
  { key: 'projects', label: '项目管理', icon: '<line x1="8" y1="6" x2="21" y2="6"/><line x1="8" y1="12" x2="21" y2="12"/><line x1="8" y1="18" x2="21" y2="18"/><circle cx="4" cy="6" r="1"/><circle cx="4" cy="12" r="1"/><circle cx="4" cy="18" r="1"/>' },
  { key: 'risk', label: '时空风险', icon: '<path d="M12 21s-7-5.5-7-11a7 7 0 0 1 14 0c0 5.5-7 11-7 11z"/><circle cx="12" cy="10" r="2.5"/>' },
  { key: 'review', label: '协同审批', icon: '<circle cx="12" cy="9" r="6"/><path d="M8.5 14.5 7 22l5-3 5 3-1.5-7.5"/>' },
  { key: 'system', label: '系统管理', icon: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.01a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.01a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>' },
]

const searchQ = ref('')
const searchResults = ref(null)
const hasResults = computed(() => {
  const r = searchResults.value
  return r && (r.projects?.length || r.pipelines?.length || r.roads?.length || r.conflicts?.length)
})

async function doSearch() {
  if (!searchQ.value) { searchResults.value = null; return }
  const { data } = await api.get('/search', { params: { q: searchQ.value } })
  searchResults.value = data
}
function goProject(id) {
  selectedProjectId.value = id
  currentModule.value = 'projects'
  searchResults.value = null
  searchQ.value = ''
}

function logout() {
  localStorage.removeItem('token'); localStorage.removeItem('username'); localStorage.removeItem('roles')
  router.push('/login')
}
</script>

<style scoped>
.app { height: 100vh; display: flex; }
.sidebar { width: 200px; background: var(--surface); border-right: 1px solid var(--border); display: flex; flex-direction: column; padding: 18px 12px; flex-shrink: 0; position: relative; }
.side-brand { display: flex; gap: 10px; align-items: center; padding: 0 8px 16px; }
.brand-mark { width: 34px; height: 34px; border-radius: 9px; background: var(--accent); color: #fff; display: flex; align-items: center; justify-content: center; font-size: 16px; font-weight: 600; }
.brand-name { font-weight: 600; font-size: 14px; }
.brand-sub { font-size: 11px; color: var(--text-3); }
.search-box { position: relative; margin-bottom: 10px; }
.search-results { position: absolute; top: 100%; left: 0; right: 0; background: var(--surface); border: 1px solid var(--border); border-radius: 8px; box-shadow: 0 8px 24px rgba(0,0,0,.1); z-index: 2000; max-height: 300px; overflow-y: auto; padding: 6px; }
.sr-group { margin-bottom: 4px; }
.sr-title { font-size: 11px; color: var(--text-3); padding: 4px 8px; }
.sr-item { padding: 6px 8px; font-size: 13px; border-radius: 6px; cursor: pointer; }
.sr-item:hover { background: #f3f4f6; }
.sr-empty { text-align: center; color: var(--text-3); font-size: 12px; padding: 12px; }
.nav { display: flex; flex-direction: column; gap: 4px; }
.nav-item { display: flex; align-items: center; gap: 10px; padding: 9px 12px; border: none; background: transparent; color: var(--text-2); border-radius: 8px; cursor: pointer; font-size: 13px; text-align: left; transition: background 150ms var(--ease-out), color 150ms, transform 160ms var(--ease-out); }
.nav-item svg { width: 17px; height: 17px; }
.nav-item:hover { background: #f3f4f6; color: var(--text); }
.nav-item.active { background: var(--accent-soft); color: var(--accent); font-weight: 500; }
.nav-item:active { transform: scale(0.97); }
.side-foot { margin-top: auto; padding: 14px 8px 4px; border-top: 1px solid var(--border); display: flex; flex-direction: column; gap: 8px; }
.role-chip { align-self: flex-start; background: var(--accent-soft); color: var(--accent); font-size: 11px; padding: 2px 8px; border-radius: 6px; }
.side-user { font-size: 13px; color: var(--text-2); }
.ghost-btn { border: 1px solid var(--border); background: var(--surface); border-radius: 7px; padding: 5px 12px; cursor: pointer; font-size: 12px; color: var(--text-2); transition: transform 160ms var(--ease-out), border-color 150ms; }
.ghost-btn:hover { border-color: var(--border-strong); }
.ghost-btn:active { transform: scale(0.97); }
.main { flex: 1; overflow: hidden; padding: 20px; }
</style>
