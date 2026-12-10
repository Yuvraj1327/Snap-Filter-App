// Supabase Auth (GoTrue) over its public REST API, using the ANON key only.
//
// The admin panel never uses the service-role key and never talks to any other
// Supabase endpoint. Whether an account is an admin is decided by FastAPI.

import { env } from '../config/env.js'
import { ApiError } from '../utils/errors.js'

// GoTrue error codes -> messages that are safe to show on the login form.
const MESSAGES = {
  invalid_credentials: 'Incorrect email or password.',
  email_not_confirmed: 'This email address has not been confirmed yet.',
  user_banned: 'This account has been disabled.',
  over_request_rate_limit: 'Too many attempts. Please wait a moment and try again.',
  over_email_send_rate_limit: 'Too many attempts. Please wait a moment and try again.',
}

export function createSupabaseAuth({ url, anonKey, fetchImpl, now = () => Date.now() }) {
  async function call(path, { method = 'POST', body, accessToken } = {}) {
    const doFetch = fetchImpl ?? globalThis.fetch
    let response
    try {
      response = await doFetch(`${url}/auth/v1${path}`, {
        method,
        headers: {
          apikey: anonKey,
          'Content-Type': 'application/json',
          Authorization: `Bearer ${accessToken ?? anonKey}`,
        },
        body: body === undefined ? undefined : JSON.stringify(body),
      })
    } catch {
      throw ApiError.network()
    }
    const payload = response.status === 204 ? null : await response.json().catch(() => null)
    if (!response.ok) {
      const code = payload?.error_code ?? payload?.code ?? 'auth_error'
      const known = typeof code === 'string' ? MESSAGES[code] : undefined
      throw new ApiError({
        code: typeof code === 'string' ? code : 'auth_error',
        message: known ?? 'Sign-in failed. Please try again.',
        status: response.status,
      })
    }
    return payload
  }

  // GoTrue returns `expires_in` (seconds); we keep an absolute expiry in ms.
  function toSession(payload) {
    if (!payload?.access_token || !payload?.refresh_token) {
      throw new ApiError({ code: 'auth_error', message: 'Sign-in failed. Please try again.' })
    }
    return {
      accessToken: payload.access_token,
      refreshToken: payload.refresh_token,
      expiresAt: now() + Number(payload.expires_in ?? 3600) * 1000,
      email: payload.user?.email ?? null,
      userId: payload.user?.id ?? null,
    }
  }

  return {
    async signInWithPassword(email, password) {
      return toSession(await call('/token?grant_type=password', { body: { email, password } }))
    },
    async refresh(refreshToken) {
      return toSession(
        await call('/token?grant_type=refresh_token', { body: { refresh_token: refreshToken } }),
      )
    },
    // Best effort: a failed server-side logout must never keep the user signed in locally.
    async signOut(accessToken) {
      try {
        await call('/logout', { accessToken })
      } catch {
        /* the local session is cleared by the caller regardless */
      }
    },
  }
}

export const supabaseAuth = createSupabaseAuth({
  url: env.supabaseUrl,
  anonKey: env.supabaseAnonKey,
})
