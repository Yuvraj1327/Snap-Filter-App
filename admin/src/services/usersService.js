import { api } from './apiClient.js'

export const usersService = {
  list: (params, options) => api.get('/admin/users', { ...options, query: params }),
  get: (id, options) => api.get(`/admin/users/${id}`, options),
  update: (id, body) => api.patch(`/admin/users/${id}`, body),
}
