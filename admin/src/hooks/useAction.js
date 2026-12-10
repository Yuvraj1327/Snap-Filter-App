import { useCallback, useState } from 'react'

import { useToast } from '../components/ui/toastContext.js'
import { errorMessage } from '../utils/errors.js'

// Runs a mutation with a busy flag and success / error toasts.
//   const { run, busy } = useAction()
//   const result = await run(() => svc.remove(id), 'Filter deleted', { onError })   // undefined on failure
export function useAction() {
  const toast = useToast()
  const [busy, setBusy] = useState(false)
  const run = useCallback(
    async (fn, successMessage, { onError } = {}) => {
      setBusy(true)
      try {
        const result = await fn()
        if (successMessage) toast.success(successMessage)
        return result === undefined ? null : result
      } catch (error) {
        onError?.(error)
        toast.error(errorMessage(error))
        return undefined
      } finally {
        setBusy(false)
      }
    },
    [toast],
  )
  return { run, busy }
}
