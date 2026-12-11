import { useCallback, useEffect, useLayoutEffect, useMemo, useState } from 'react'

import { applyTheme, loadTheme, normalizeTheme, resolveTheme, saveTheme } from '../utils/theme.js'
import { ThemeContext } from './themeContext.js'

const query = () => (typeof matchMedia === 'function' ? matchMedia('(prefers-color-scheme: dark)') : null)

export function ThemeProvider({ children }) {
  const [theme, setThemeState] = useState(() => loadTheme(localStorage))
  const [systemDark, setSystemDark] = useState(() => query()?.matches ?? false)

  useEffect(() => {
    const media = query()
    if (!media) return undefined
    const onChange = (e) => setSystemDark(e.matches)
    media.addEventListener('change', onChange)
    return () => media.removeEventListener('change', onChange)
  }, [])

  const resolved = resolveTheme(theme, systemDark)
  useLayoutEffect(() => {
    applyTheme(document.documentElement, theme, systemDark)
  }, [theme, systemDark])

  const setTheme = useCallback((next) => {
    const value = normalizeTheme(next)
    saveTheme(localStorage, value)
    setThemeState(value)
  }, [])

  const value = useMemo(() => ({ theme, resolved, setTheme }), [theme, resolved, setTheme])
  return <ThemeContext.Provider value={value}>{children}</ThemeContext.Provider>
}
