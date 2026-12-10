import { api } from './apiClient.js'

export const categoriesService = {
  list: (params, options) => api.get('/admin/categories', { ...options, query: params }),
  get: (id, options) => api.get(`/admin/categories/${id}`, options),
  create: (body) => api.post('/admin/categories', body),
  update: (id, body) => api.patch(`/admin/categories/${id}`, body),
  enable: (id) => api.post(`/admin/categories/${id}/enable`),
  disable: (id) => api.post(`/admin/categories/${id}/disable`),
  remove: (id) => api.delete(`/admin/categories/${id}`),
}

// Every category (the backend caps a page at 100), for dropdowns.
export async function listAllCategories(options) {
  const items = []
  for (let page = 1; ; page++) {
    const result = await categoriesService.list({ page, page_size: 100 }, options)
    items.push(...result.items)
    if (items.length >= result.total || result.items.length === 0) return items
  }
}
