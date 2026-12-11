// Account security through Supabase Auth (anon key only; no service role).
//
// Changing a password or email always starts by re-checking the CURRENT password. That also
// gives us a fresh token, which Supabase's "secure password change" rule requires. The extra
// session this creates is closed again (scope 'local') so it never lingers.

import { ApiError } from '../utils/errors.js'

// Supabase redirects to /reset-password from the reset email with the recovery token in the URL
// fragment (#access_token=...&type=recovery). Returns that token, or null for any other URL.
export function readRecoveryToken(hash) {
  const params = new URLSearchParams(String(hash ?? '').replace(/^#/, ''))
  return params.get('type') === 'recovery' ? params.get('access_token') : null
}

const WRONG_PASSWORD = 'Your current password is incorrect.'

export function createSecurityService({ auth, getEmail, getAccessToken, origin = () => globalThis.location?.origin ?? '' }) {
  async function withFreshSession(currentPassword, action) {
    const email = getEmail()
    if (!email) throw new ApiError({ code: 'auth_error', message: 'Your session has expired. Please sign in again.' })
    let fresh
    try {
      fresh = await auth.signInWithPassword(email, currentPassword)
    } catch (error) {
      if (error?.code === 'invalid_credentials') {
        throw new ApiError({ code: 'invalid_credentials', message: WRONG_PASSWORD, status: error.status })
      }
      throw error
    }
    try {
      return await action(fresh.accessToken)
    } finally {
      await auth.signOut(fresh.accessToken, { scope: 'local' })
    }
  }

  return {
    changePassword: ({ currentPassword, newPassword }) =>
      withFreshSession(currentPassword, (token) => auth.updateUser(token, { password: newPassword })),

    // Resolves with the address the confirmation was sent to. The email on the account only
    // changes after the link in that message is opened.
    changeEmail: ({ currentPassword, newEmail }) =>
      withFreshSession(currentPassword, async (token) => {
        await auth.updateUser(token, { email: newEmail.trim() })
        return newEmail.trim()
      }),

    sendPasswordReset: (email = getEmail()) => auth.recover(email, `${origin()}/reset-password`),

    async signOutOtherSessions() {
      const token = await getAccessToken()
      if (!token) throw new ApiError({ code: 'auth_error', message: 'Your session has expired. Please sign in again.' })
      await auth.signOutOtherSessions(token)
    },

    // Used by the reset-password page: the recovery link carries its own short-lived token.
    resetPasswordWithToken: (recoveryToken, newPassword) => auth.updateUser(recoveryToken, { password: newPassword }),
  }
}
