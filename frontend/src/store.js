import { ref } from 'vue'

// 跨组件共享的简单状态（当前模块 + 选中的项目/冲突）
export const currentModule = ref('dashboard')
export const selectedProjectId = ref(null)
export const selectedConflictId = ref(null)
