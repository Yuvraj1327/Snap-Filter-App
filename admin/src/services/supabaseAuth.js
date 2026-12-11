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
  email_exists: 'That email address is already in use by another account.',
  email_address_invalid: 'Enter a valid email address.',
  same_password: 'The new password must be different from the current one.',
  weak_password: 'That password is too weak. Use at least 8 characters with letters and numbers.',
  reauthentication_needed: 'For security, please sign in again and retry.',
  session_expired: 'This link has expired. Request a new one.',
  bad_jwt: 'This link is invalid or has expired. Request a new one.',
  user_not_found: 'This link is invalid or has expired. Request a new one.',
}

export function createSupabaseAuth({ url, anonKey, fetchImpl, now = () => Date.now() }) {
  async function call(path, { method = 'POST', body, accessToken, fallback = 'Sign-in failed. Please try again.' } = {}) {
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
        message: known ?? fallback,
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
    // scope: omitted/'global' = every session of the user, 'local' = only this token's session.
    async signOut(accessToken, { scope } = {}) {
      try {
        await call(`/logout${scope ? `?scope=${scope}` : ''}`, { accessToken })
      } catch {
        /* the local session is cleared by the caller regardless */
      }
    },

    // Unlike signOut this reports failure: the admin asked for it and must know whether it worked.
    async signOutOtherSessions(accessToken) {
      await call('/logout?scope=others', { accessToken, fallback: 'Other sessions could not be signed out. Please try again.' })
    },

    // Changes the email and/or password of the account the token belongs to. For an email
    // change, Supabase sends a confirmation link; the address only changes once it is used.
    async updateUser(accessToken, attributes) {
      return call('/user', {
        method: 'PUT',
        accessToken,
        body: attributes,
        fallback: 'The change could not be saved. Please try again.',
      })
    },

    // Emails a password-reset link. Supabase answers the same whether or not the address
    // exists, so this never reveals which emails have accounts.
    async recover(email, redirectTo) {
      await call(`/recover${redirectTo ? `?redirect_to=${encodeURIComponent(redirectTo)}` : ''}`, {
        body: { email },
        fallback: 'The reset email could not be sent. Please try again.',
      })
    },
  }
}

export const supabaseAuth = createSupabaseAuth({
  url: env.supabaseUrl,
  anonKey: env.supabaseAnonKey,
})
