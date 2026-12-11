import { api } from './apiClient.js'

export const feedbackService = {
  summary: (options) => api.get('/admin/feedback/summary', options),
  list: (params, options) => api.get('/admin/feedback', { ...options, query: params }),
  update: (id, body) => api.patch(`/admin/feedback/${id}`, body),
  remove: (id) => api.delete(`/admin/feedback/${id}`),
}
