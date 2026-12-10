import { api } from './apiClient.js'

export const notificationsService = {
  list: (params, options) => api.get('/admin/notifications', { ...options, query: params }),
  get: (id, options) => api.get(`/admin/notifications/${id}`, options),
  create: (body) => api.post('/admin/notifications', body),
  // audience: { type: 'all' } | { type: 'users', user_ids: [...] }
  send: (id, audience) => api.post(`/admin/notifications/${id}/send`, audience ? { audience } : undefined),
}
