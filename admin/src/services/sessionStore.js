// Persists the Supabase session so a page reload keeps the admin signed in.
//
// Only the session issued by Supabase Auth for the ANON key is stored. Admin
// rights are NOT stored: they are re-verified through FastAPI on every load.

const KEY = 'snapfilter.admin.session'

function isValid(value) {
  return (
    value &&
    typeof value.accessToken === 'string' &&
    typeof value.refreshToken === 'string' &&
    typeof value.expiresAt === 'number'
  )
}

export function createSessionStore(storage) {
  return {
    load() {
      try {
        const parsed = JSON.parse(storage.getItem(KEY) ?? 'null')
        return isValid(parsed) ? parsed : null
      } catch {
        return null
      }
    },
    save(session) {
      try {
        storage.setItem(KEY, JSON.stringify(session))
      } catch {
        /* storage full / unavailable: the session just will not survive a reload */
      }
    },
    clear() {
      try {
        storage.removeItem(KEY)
      } catch {
        /* nothing to do */
      }
    },
  }
}

export function createMemoryStorage() {
  const map = new Map()
  return {
    getItem: (key) => (map.has(key) ? map.get(key) : null),
    setItem: (key, value) => void map.set(key, String(value)),
    removeItem: (key) => void map.delete(key),
  }
}

export const sessionStore = createSessionStore(
  typeof localStorage === 'undefined' ? createMemoryStorage() : localStorage,
)
