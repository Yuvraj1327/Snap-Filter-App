import { api } from './apiClient.js'

export const dashboardService = {
  get: (options) => api.get('/admin/dashboard', options),
}
