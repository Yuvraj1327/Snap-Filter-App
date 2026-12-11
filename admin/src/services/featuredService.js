import { api } from './apiClient.js'

export const featuredService = {
  list: (options) => api.get('/admin/featured-filters', options),
  feature: (id, featuredOrder = 0) => api.put(`/admin/featured-filters/${id}`, { featured_order: featuredOrder }),
  unfeature: (id) => api.delete(`/admin/featured-filters/${id}`),
}
