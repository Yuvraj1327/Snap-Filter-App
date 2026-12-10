import { useCallback, useEffect, useRef, useState } from 'react'

import { ApiError, isApiError } from '../utils/errors.js'

// Loads data through a service function. Cancels in-flight requests when the inputs
// change or the component unmounts, and keeps the previous data while reloading so
// tables do not flash empty between pages.
//
//   const { data, error, loading, reload } = useResource((signal) => svc.list(params, { signal }), [key])
//
// `deps` must be primitives (they are compared by value).
export function useResource(fetcher, deps) {
  const [nonce, setNonce] = useState(0)
  const [settled, setSettled] = useState({ id: null, data: null, error: null })
  const fetcherRef = useRef(fetcher)
  useEffect(() => {
    fetcherRef.current = fetcher
  })

  const requestId = `${nonce}:${JSON.stringify(deps)}`

  useEffect(() => {
    const controller = new AbortController()
    fetcherRef
      .current(controller.signal)
      .then((data) => setSettled({ id: requestId, data, error: null }))
      .catch((error) => {
        if (controller.signal.aborted || error?.name === 'AbortError') return
        setSettled((s) => ({ id: requestId, data: s.data, error: isApiError(error) ? error : ApiError.unknown() }))
      })
    return () => controller.abort()
  }, [requestId])

  const reload = useCallback(() => setNonce((n) => n + 1), [])
  const loading = settled.id !== requestId
  // A stale error is hidden while a new request is running.
  return { data: settled.data, error: loading ? null : settled.error, loading, reload }
}
