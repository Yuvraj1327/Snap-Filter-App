// Framework-free auth state machine. React reads it through `AuthContext`.
//
//   loading --init()--> signedIn | signedOut
//   signedOut --login()--> signedIn            (only if FastAPI says is_admin)
//   signedIn --401 after refresh / logout / 403--> signedOut (+ notice)
//
// Admin rights are decided by the backend (`GET /auth/permissions`, and every
// /admin/* route re-checks). This controller only avoids showing the UI to
// someone the backend has already rejected.

import { ApiError, isApiError } from '../utils/errors.js'

export const NOTICE = Object.freeze({
  EXPIRED: 'expired',
  FORBIDDEN: 'forbidden',
})

const MESSAGES = {
  [NOTICE.EXPIRED]: 'Your session has expired. Please sign in again.',
  [NOTICE.FORBIDDEN]: 'This account does not have administrator access.',
}

export function createAuthController({
  auth,
  api,
  store,
  now = () => Date.now(),
  refreshSkewMs = 60_000,
}) {
  let session = null
  let state = { status: 'loading', admin: null, email: null, notice: null }
  let refreshing = null
  const listeners = new Set()

  function setState(next) {
    state = { ...state, ...next }
    listeners.forEach((listener) => listener())
  }

  function signedOut(noticeKind = null) {
    session = null
    store.clear()
    setState({
      status: 'signedOut',
      admin: null,
      email: null,
      notice: noticeKind ? { kind: noticeKind, message: MESSAGES[noticeKind] } : null,
    })
  }

  async function refreshSession() {
    if (!session) return false
    refreshing ??= (async () => {
      try {
        session = await auth.refresh(session.refreshToken)
        store.save(session)
        return true
      } catch {
        return false
      } finally {
        refreshing = null
      }
    })()
    return refreshing
  }

  // Returns a token that is valid for at least `refreshSkewMs`; refreshes ahead of expiry.
  async function getAccessToken() {
    if (!session) return null
    if (session.expiresAt - now() <= refreshSkewMs) await refreshSession()
    return session?.accessToken ?? null
  }

  async function verifyAdmin() {
    const permissions = await api.get('/auth/permissions')
    if (!permissions?.is_admin || !permissions?.is_active) {
      throw new ApiError({ code: 'admin_required', message: MESSAGES[NOTICE.FORBIDDEN], status: 403 })
    }
    return permissions
  }

  async function establish(nextSession) {
    session = nextSession
    try {
      const admin = await verifyAdmin()
      store.save(session)
      setState({ status: 'signedIn', admin, email: session.email, notice: null })
    } catch (error) {
      if (isApiError(error) && error.status === 403) {
        const token = session?.accessToken
        signedOut(NOTICE.FORBIDDEN)
        if (token) await auth.signOut(token)
      } else if (isApiError(error) && error.status === 401) {
        signedOut(NOTICE.EXPIRED)
      } else {
        // Network / server trouble: keep whatever is stored, but hold no half-verified session.
        session = null
      }
      throw error
    }
  }

  const controller = {
    subscribe(listener) {
      listeners.add(listener)
      return () => listeners.delete(listener)
    },
    getState: () => state,
    getAccessToken,
    refreshSession,

    // Restores a stored session after a page reload, re-verifying admin rights with FastAPI.
    async init() {
      const stored = store.load()
      if (!stored) return signedOut()
      try {
        await establish(stored)
      } catch {
        // 401/403 already moved us to signedOut. For network or server errors the stored
        // session is kept (a reload can recover) but the UI must not hang on "loading".
        if (state.status === 'loading') {
          setState({ status: 'signedOut', admin: null, email: null, notice: null })
        }
      }
    },

    async login(email, password) {
      const next = await auth.signInWithPassword(email.trim(), password)
      await establish(next)
    },

    async logout() {
      const token = session?.accessToken
      signedOut()
      if (token) await auth.signOut(token)
    },

    // Wired into the API client.
    handleUnauthorized() {
      if (state.status !== 'signedOut') signedOut(NOTICE.EXPIRED)
    },
    handleForbidden(error) {
      // Only the admin gate counts: other 403s (e.g. "cannot change your own role") are
      // ordinary validation-style refusals and must not sign the admin out.
      if (error?.code === 'admin_required' && state.status !== 'signedOut') {
        const token = session?.accessToken
        signedOut(NOTICE.FORBIDDEN)
        if (token) void auth.signOut(token)
      }
    },
  }

  api.configure({
    getAccessToken: controller.getAccessToken,
    refreshSession: controller.refreshSession,
    onUnauthorized: controller.handleUnauthorized,
    onForbidden: controller.handleForbidden,
  })

  return controller
}
