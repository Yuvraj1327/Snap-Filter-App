import { useEffect } from 'react'

// Closes a popover on Escape or a click outside `ref` while it is open.
export function useDismiss(ref, open, close) {
  useEffect(() => {
    if (!open) return undefined
    const handler = (e) => {
      if (e.type === 'keydown' ? e.key === 'Escape' : !ref.current?.contains(e.target)) close()
    }
    document.addEventListener('mousedown', handler)
    document.addEventListener('keydown', handler)
    return () => {
      document.removeEventListener('mousedown', handler)
      document.removeEventListener('keydown', handler)
    }
  }, [ref, open, close])
}
