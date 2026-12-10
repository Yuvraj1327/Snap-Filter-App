import { api } from './apiClient.js'

export const reportsService = {
  usage: (params, options) => api.get('/admin/reports/usage', { ...options, query: params }),
  filters: (params, options) => api.get('/admin/reports/filters', { ...options, query: params }),
  users: (params, options) => api.get('/admin/reports/users', { ...options, query: params }),
  downloads: (params, options) => api.get('/admin/reports/downloads', { ...options, query: params }),
}
