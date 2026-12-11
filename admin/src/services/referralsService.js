import { api } from './apiClient.js'

export const referralsService = {
  summary: (options) => api.get('/admin/referrals/summary', options),
  list: (params, options) => api.get('/admin/referrals', { ...options, query: params }),
  revoke: (id) => api.delete(`/admin/referrals/${id}`),
}
