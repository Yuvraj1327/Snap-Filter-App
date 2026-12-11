import assert from 'node:assert/strict'
import { test } from 'node:test'

import { ApiError } from '../utils/errors.js'
import { createSecurityService, readRecoveryToken } from './securityService.js'

// A recording stand-in for the Supabase auth client.
function fakeAuth({ signInError } = {}) {
  const calls = []
  return {
    calls,
    async signInWithPassword(email, password) {
      calls.push(['signIn', email, password])
      if (signInError) throw signInError
      return { accessToken: 'fresh-token' }
    },
    async updateUser(token, attrs) {
      calls.push(['updateUser', token, attrs])
      return { id: 'u' }
    },
    async signOut(token, opts) {
      calls.push(['signOut', token, opts])
    },
    async recover(email, redirect) {
      calls.push(['recover', email, redirect])
    },
    async signOutOtherSessions(token) {
      calls.push(['others', token])
    },
  }
}
const make = (auth, extra = {}) => createSecurityService({ auth, getEmail: () => 'ada@x.test', getAccessToken: async () => 'live-token', origin: () => 'https://admin.test', ...extra })

test('changing the password re-checks the current one, updates with the fresh token, then closes that extra session locally', async () => {
  const auth = fakeAuth()
  await make(auth).changePassword({ currentPassword: 'old', newPassword: 'new-secret-1' })
  assert.deepEqual(auth.calls, [
    ['signIn', 'ada@x.test', 'old'],
    ['updateUser', 'fresh-token', { password: 'new-secret-1' }],
    ['signOut', 'fresh-token', { scope: 'local' }], // never 'global': that would sign the admin out everywhere
  ])
})

test('a wrong current password stops everything and says so plainly', async () => {
  const auth = fakeAuth({ signInError: new ApiError({ code: 'invalid_credentials', message: 'Incorrect email or password.', status: 400 }) })
  await assert.rejects(make(auth).changePassword({ currentPassword: 'wrong', newPassword: 'new-secret-1' }), (e) => e.code === 'invalid_credentials' && e.message === 'Your current password is incorrect.')
  assert.deepEqual(auth.calls.map((c) => c[0]), ['signIn']) // nothing was changed
})

test('other sign-in failures (network, rate limit) pass through unchanged', async () => {
  const boom = new ApiError({ code: 'over_request_rate_limit', message: 'Too many attempts.' })
  await assert.rejects(make(fakeAuth({ signInError: boom })).changePassword({ currentPassword: 'x', newPassword: 'y' }), (e) => e === boom)
})

test('the temporary session is closed even when the update itself fails', async () => {
  const auth = fakeAuth()
  auth.updateUser = async () => {
    throw new ApiError({ code: 'weak_password', message: 'That password is too weak.' })
  }
  await assert.rejects(make(auth).changePassword({ currentPassword: 'old', newPassword: 'abc' }), /too weak/)
  assert.deepEqual(auth.calls.at(-1), ['signOut', 'fresh-token', { scope: 'local' }])
})

test('email change goes through Supabase verification and reports the pending address', async () => {
  const auth = fakeAuth()
  const target = await make(auth).changeEmail({ currentPassword: 'pw', newEmail: '  new@x.test ' })
  assert.equal(target, 'new@x.test')
  assert.deepEqual(auth.calls[1], ['updateUser', 'fresh-token', { email: 'new@x.test' }])
})

test('without a signed-in email nothing is attempted', async () => {
  const auth = fakeAuth()
  await assert.rejects(make(auth, { getEmail: () => null }).changePassword({ currentPassword: 'x', newPassword: 'y' }), /sign in again/)
  assert.equal(auth.calls.length, 0)
})

test('password reset email points back to this panel; a login-page address can be passed explicitly', async () => {
  const auth = fakeAuth()
  await make(auth).sendPasswordReset()
  await make(auth, { getEmail: () => null }).sendPasswordReset('typed@x.test')
  assert.deepEqual(auth.calls, [['recover', 'ada@x.test', 'https://admin.test/reset-password'], ['recover', 'typed@x.test', 'https://admin.test/reset-password']])
})

test('signing out other sessions uses the live token and reports failure', async () => {
  const auth = fakeAuth()
  await make(auth).signOutOtherSessions()
  assert.deepEqual(auth.calls, [['others', 'live-token']])
  await assert.rejects(make(auth, { getAccessToken: async () => null }).signOutOtherSessions(), /sign in again/)
})

test('reset page: the recovery token is read only from a recovery link', () => {
  assert.equal(readRecoveryToken('#access_token=abc&refresh_token=r&type=recovery'), 'abc')
  assert.equal(readRecoveryToken('#access_token=abc&type=signup'), null)
  assert.equal(readRecoveryToken('#type=recovery'), null)
  assert.equal(readRecoveryToken(''), null)
  assert.equal(readRecoveryToken(undefined), null)
})

test('the new password from a reset link is sent with the link token, not the admin session', async () => {
  const auth = fakeAuth()
  await make(auth).resetPasswordWithToken('recovery-token', 'new-secret-1')
  assert.deepEqual(auth.calls, [['updateUser', 'recovery-token', { password: 'new-secret-1' }]])
})
