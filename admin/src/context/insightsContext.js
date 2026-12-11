import { createContext, useContext } from 'react'

// The dashboard-insights resource, loaded once by the layout and shared by the top bar
// (notification bell, Feedback badge) and the dashboard, so nothing is fetched twice.
export const InsightsContext = createContext({ data: null, error: null, loading: true, reload: () => {} })

export function useInsights() {
  return useContext(InsightsContext)
}
