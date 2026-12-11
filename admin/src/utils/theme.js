// Light / dark / system theme. Light is the default; `system` is an explicit choice. The choice is kept in localStorage (instant, no flash on
// reload) and mirrored to the admin's saved preferences on the server (follows them across
// browsers). `system` (only when chosen) follows the operating-system setting live.

export const THEME_KEY = 'snapfilter.admin.theme'
export const THEMES = Object.freeze(['light', 'dark', 'system'])

export const DEFAULT_THEME = 'light'

export function normalizeTheme(value) {
  return THEMES.includes(value) ? value : DEFAULT_THEME
}

export function resolveTheme(mode, systemPrefersDark) {
  const theme = normalizeTheme(mode)
  return theme === 'system' ? (systemPrefersDark ? 'dark' : 'light') : theme
}

export function loadTheme(storage) {
  try {
    return normalizeTheme(storage.getItem(THEME_KEY))
  } catch {
    return DEFAULT_THEME
  }
}

export function saveTheme(storage, mode) {
  try {
    storage.setItem(THEME_KEY, normalizeTheme(mode))
  } catch {
    /* storage unavailable: the choice still applies for this visit */
  }
}

export function applyTheme(root, mode, systemPrefersDark) {
  const resolved = resolveTheme(mode, systemPrefersDark)
  root.dataset.theme = resolved
  root.style.colorScheme = resolved
  return resolved
}
