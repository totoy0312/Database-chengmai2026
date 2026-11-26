import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

// /api 代理到 Spring Boot 后端，避免跨域
export default defineConfig({
  plugins: [vue()],
  server: {
    port: 5173,
    proxy: {
      '/api': {
        target: 'http://localhost:8080',
        changeOrigin: true
      }
    }
  }
})
