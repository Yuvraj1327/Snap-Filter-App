import { useMemo } from 'react'

import { useResource } from '../hooks/useResource.js'
import { dashboardService } from '../services/dashboardService.js'
import { InsightsContext } from './insightsContext.js'

export function InsightsProvider({ children }) {
  const { data, error, loading, reload } = useResource((signal) => dashboardService.insights({ days: 30 }, { signal }), [])
  const value = useMemo(() => ({ data, error, loading, reload }), [data, error, loading, reload])
  return <InsightsContext.Provider value={value}>{children}</InsightsContext.Provider>
}
