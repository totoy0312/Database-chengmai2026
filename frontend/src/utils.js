export const statusText = s => ({
  draft: '草稿', submitted: '已提交', under_review: '审核中', approved: '已批准',
  rejected: '驳回', in_construction: '施工中', completed: '已完成', accepted: '已验收'
}[s] || s)

export const statusTag = s => ({
  draft: 'info', submitted: 'primary', under_review: 'warning', approved: 'success',
  rejected: 'danger', in_construction: 'warning', completed: 'success', accepted: 'success'
}[s] || 'info')

export const statusColor = s => ({
  draft: '#9ca3af', submitted: '#2563eb', under_review: '#d97706', approved: '#16a34a',
  rejected: '#dc2626', in_construction: '#d97706', completed: '#16a34a', accepted: '#0d9488'
}[s] || '#9ca3af')

export const roleName = r => ({
  CONSTRUCTION: '施工单位', PIPELINE_OWNER: '管线权属', APPROVER: '审批部门',
  TRAFFIC: '交通管理', ADMIN: '管理员', AUDITOR: '审计'
}[r] || r)

export const fmtDate = s => (s || '').slice(0, 10)

export const pipelineColor = t => ({ 燃气: '#ef4444', 供水: '#0ea5e9', 电力: '#f59e0b' }[t] || '#ef4444')

export const conflictMeta = {
  c1_空间冲突: { color: '#ef4444', label: '空间冲突' },
  c2_安全距离: { color: '#f59e0b', label: '安全距离' },
  c3_跨项目时间冲突: { color: '#8b5cf6', label: '跨项目时间冲突' },
  c4_交通影响: { color: '#2563eb', label: '交通影响' },
  c5_敏感场所: { color: '#0d9488', label: '敏感场所' },
  c6_重复开挖: { color: '#db2777', label: '重复开挖' },
}
