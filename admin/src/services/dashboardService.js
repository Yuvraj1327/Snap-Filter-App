import { api } from './apiClient.js'

export const dashboardService = {
  get: (options) => api.get('/admin/dashboard', options),
  insights: (params, options) => api.get('/admin/dashboard/insights', { ...options, query: params }),
}
