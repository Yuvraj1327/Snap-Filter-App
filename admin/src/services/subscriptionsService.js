import { api } from './apiClient.js'

// Admins can list subscriptions and create MANUAL grants (source = "manual"). Store
// purchases are verified only by the customer endpoint /subscriptions/verify-purchase
// against Google Play / the App Store; there is deliberately no way to do it from here.
export const subscriptionsService = {
  list: (params, options) => api.get('/admin/subscriptions', { ...options, query: params }),
  get: (id, options) => api.get(`/admin/subscriptions/${id}`, options),
  grantManual: (body) => api.post('/admin/subscriptions', body),
  update: (id, body) => api.patch(`/admin/subscriptions/${id}`, body),
}
