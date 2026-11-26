<template>
  <div class="login-wrap">
    <div class="login-card card">
      <div class="brand">
        <div class="brand-mark">枢</div>
        <div>
          <h1>城脉·智枢</h1>
          <p>城市道路工程时空协同与风险决策平台</p>
        </div>
      </div>

      <el-form @submit.prevent="doLogin" class="form">
        <label class="field-label">用户名</label>
        <el-input v-model="username" size="large" placeholder="用户名" />
        <label class="field-label">密码</label>
        <el-input v-model="password" type="password" size="large" placeholder="密码" show-password @keyup.enter="doLogin" />
        <button type="submit" class="submit pressable" :disabled="loading">
          {{ loading ? '登录中…' : '登 录' }}
        </button>
      </el-form>

      <div class="divider">演示账号（点击填充，密码均 123456）</div>
      <div class="accounts">
        <button v-for="a in accounts" :key="a.u" class="account pressable" @click="fill(a)">
          <span class="dot" :style="{ background: a.color }"></span>
          <span class="acc-name">{{ a.name }}</span>
          <span class="acc-role">{{ a.role }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup>
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { ElMessage } from 'element-plus'
import api from '../api'

const router = useRouter()
const username = ref('construction')
const password = ref('123456')
const loading = ref(false)

const accounts = [
  { u: 'construction', name: '施工单位', role: '申报', color: '#2563eb' },
  { u: 'gas',          name: '燃气公司', role: '管线权属', color: '#dc2626' },
  { u: 'water',        name: '供水公司', role: '管线权属', color: '#0ea5e9' },
  { u: 'approver',     name: '住建委',   role: '审批', color: '#16a34a' },
  { u: 'traffic',      name: '交管局',   role: '交通管理', color: '#d97706' },
  { u: 'admin',        name: '管理员',   role: '系统管理', color: '#6b7280' },
]

function fill(a) { username.value = a.u; password.value = '123456' }

async function doLogin() {
  loading.value = true
  try {
    const { data } = await api.post('/auth/login', { username: username.value, password: password.value })
    localStorage.setItem('token', data.token)
    localStorage.setItem('username', data.username)
    localStorage.setItem('roles', JSON.stringify(data.roles || []))
    router.push('/')
  } catch (e) {
    ElMessage.error(e.response?.data?.error || '登录失败')
  } finally {
    loading.value = false
  }
}
</script>

<style scoped>
.login-wrap { height: 100vh; display: flex; align-items: center; justify-content: center; padding: 20px; background: linear-gradient(180deg, #f8f9fb 0%, #eef1f6 100%); }
.login-card { width: 400px; padding: 32px; }
.brand { display: flex; gap: 14px; align-items: center; margin-bottom: 24px; }
.brand-mark {
  width: 44px; height: 44px; border-radius: 12px; background: var(--accent); color: #fff;
  display: flex; align-items: center; justify-content: center; font-size: 20px; font-weight: 600;
}
.brand h1 { margin: 0; font-size: 20px; }
.brand p { margin: 2px 0 0; color: var(--text-2); font-size: 12px; }
.field-label { display: block; font-size: 12px; color: var(--text-2); margin: 14px 0 6px; }
.submit {
  width: 100%; margin-top: 20px; padding: 11px; border: none; border-radius: 8px; cursor: pointer;
  background: var(--accent); color: #fff; font-size: 14px; font-weight: 500;
  transition: transform 160ms var(--ease-out), opacity 160ms;
}
.submit:active { transform: scale(0.97); }
.submit:disabled { opacity: .6; cursor: default; }
.divider { margin: 24px 0 12px; text-align: center; color: var(--text-3); font-size: 12px; }
.accounts { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
.account {
  display: flex; align-items: center; gap: 8px; padding: 9px 10px; border: 1px solid var(--border);
  border-radius: 9px; background: var(--surface); cursor: pointer; font-size: 13px; color: var(--text);
  transition: border-color 150ms var(--ease-out), transform 160ms var(--ease-out);
}
.account:hover { border-color: var(--border-strong); }
.account:active { transform: scale(0.97); }
.dot { width: 8px; height: 8px; border-radius: 50%; flex-shrink: 0; }
.acc-name { font-weight: 500; }
.acc-role { color: var(--text-3); font-size: 12px; margin-left: auto; }
</style>
