import { api } from './apiClient.js'

export const plansService = {
  list: (params, options) => api.get('/admin/subscription-plans', { ...options, query: params }),
  get: (id, options) => api.get(`/admin/subscription-plans/${id}`, options),
  create: (body) => api.post('/admin/subscription-plans', body),
  update: (id, body) => api.patch(`/admin/subscription-plans/${id}`, body),
  enable: (id) => api.post(`/admin/subscription-plans/${id}/enable`),
  disable: (id) => api.post(`/admin/subscription-plans/${id}/disable`),
}
