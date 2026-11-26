import axios from 'axios'

const api = axios.create({ baseURL: '/api' })

// 请求拦截：自动带上 JWT
api.interceptors.request.use(config => {
  const token = localStorage.getItem('token')
  if (token) config.headers.Authorization = 'Bearer ' + token
  return config
})

// 响应拦截：401/403 跳回登录
api.interceptors.response.use(
  r => r,
  err => {
    if (err.response && (err.response.status === 401 || err.response.status === 403)) {
      localStorage.removeItem('token')
      if (location.hash !== '#/login') location.hash = '#/login'
    }
    return Promise.reject(err)
  }
)

export default api
