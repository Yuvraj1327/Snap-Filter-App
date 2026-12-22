import { api } from './apiClient.js'

// Revenue is DERIVED, not recorded: the backend sums store-verified subscriptions at their plan's reference price and says so in
// every response (`amount_basis`). Manual grants are excluded. See docs/ADMIN_REVENUE_STYLES.md.
export const revenueService = {
  monetization: (options) => api.get('/admin/revenue/monetization', options),
  overview: (params, options) => api.get('/admin/revenue/overview', { ...options, query: params }),
  transactions: (params, options) => api.get('/admin/revenue/transactions', { ...options, query: params }),
}
