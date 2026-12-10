import assert from 'node:assert/strict'
import { test } from 'node:test'

import { ApiError } from '../utils/errors.js'
import { createApiClient } from './apiClient.js'
import { createAuthController, NOTICE } from './authController.js'
import { createMemoryStorage, createSessionStore } from './sessionStore.js'

const envelope = (code, message) => ({ error: { code, message, details: null } })

function setup({ permissions, routes = {}, now = () => 1_000_000 } = {}) {
  const calls = []
  const fetchImpl = async (url, init) => {
    const path = url.replace('http://x/api/v1', '')
    calls.push({ path, auth: init.headers.Authorization })
    const handler = routes[path] ?? (path === '/auth/permissions' ? () => ({ status: 200, body: permissions }) : null)
    const res = handler ? handler(init) : { status: 404, body: envelope('not_found', 'nope') }
    return { ok: res.status < 300, status: res.status, json: async () => res.body }
  }
  const api = createApiClient({ baseUrl: 'http://x/api/v1', fetchImpl })
  const log = { signOut: [], refresh: 0 }
  const auth = {
    signInWithPassword: async (email, password) => {
      if (password !== 'good') throw new ApiError({ code: 'invalid_credentials', message: 'Incorrect email or password.', status: 400 })
      return { accessToken: 'A1', refreshToken: 'R1', expiresAt: now() + 3_600_000, email, userId: 'u1' }
    },
    refresh: async () => {
      log.refresh++
      return { accessToken: `A${log.refresh + 1}`, refreshToken: `R${log.refresh + 1}`, expiresAt: now() + 3_600_000, email: 'a@x.test', userId: 'u1' }
    },
    signOut: async (t) => void log.signOut.push(t),
  }
  const store = createSessionStore(createMemoryStorage())
  const controller = createAuthController({ auth, api, store, now })
  return { controller, store, log, calls, api }
}

const ADMIN = { user_id: 'u1', role: 'admin', is_admin: true, is_customer: false, is_active: true }
const CUSTOMER = { user_id: 'u2', role: 'customer', is_admin: false, is_customer: true, is_active: true }

test('invalid credentials: error surfaces, nothing is stored, state stays signedOut', async () => {
  const { controller, store } = setup({ permissions: ADMIN })
  await controller.init()
  await assert.rejects(controller.login('a@x.test', 'bad'), (e) => e.code === 'invalid_credentials')
  assert.equal(controller.getState().status, 'signedOut')
  assert.equal(store.load(), null)
})

test('an admin signs in; the session is persisted and verified through FastAPI', async () => {
  const { controller, store, calls } = setup({ permissions: ADMIN })
  await controller.login('a@x.test', 'good')
  assert.equal(controller.getState().status, 'signedIn')
  assert.equal(controller.getState().admin.is_admin, true)
  assert.equal(calls[0].path, '/auth/permissions')
  assert.equal(calls[0].auth, 'Bearer A1')
  assert.equal(store.load().accessToken, 'A1')
})

test('a customer account is rejected, signed out remotely and never persisted', async () => {
  const { controller, store, log } = setup({ permissions: CUSTOMER })
  await assert.rejects(controller.login('c@x.test', 'good'), (e) => e.status === 403)
  const state = controller.getState()
  assert.equal(state.status, 'signedOut')
  assert.equal(state.notice.kind, NOTICE.FORBIDDEN)
  assert.equal(store.load(), null)
  assert.deepEqual(log.signOut, ['A1'])
})

test('a disabled admin account is rejected', async () => {
  const { controller } = setup({ permissions: { ...ADMIN, is_active: false } })
  await assert.rejects(controller.login('a@x.test', 'good'))
  assert.equal(controller.getState().status, 'signedOut')
})

test('a 403 from the backend during verification is treated as no access', async () => {
  const { controller } = setup({ routes: { '/auth/permissions': () => ({ status: 403, body: envelope('account_disabled', 'off') }) } })
  await assert.rejects(controller.login('a@x.test', 'good'))
  assert.equal(controller.getState().notice.kind, NOTICE.FORBIDDEN)
})

test('session persists across a reload (init re-verifies with FastAPI)', async () => {
  const first = setup({ permissions: ADMIN })
  await first.controller.login('a@x.test', 'good')
  const saved = first.store.load()

  const second = setup({ permissions: ADMIN })
  second.store.save(saved)
  await second.controller.init()
  assert.equal(second.controller.getState().status, 'signedIn')
  assert.equal(second.calls[0].path, '/auth/permissions')
})

test('init with a stored session that FastAPI no longer accepts as admin signs out', async () => {
  const { controller, store } = setup({ permissions: CUSTOMER })
  store.save({ accessToken: 'A', refreshToken: 'R', expiresAt: 9e12 })
  await controller.init()
  assert.equal(controller.getState().status, 'signedOut')
  assert.equal(store.load(), null)
})

test('init with no stored session is signedOut without any request', async () => {
  const { controller, calls } = setup({ permissions: ADMIN })
  await controller.init()
  assert.equal(controller.getState().status, 'signedOut')
  assert.equal(calls.length, 0)
})

test('a server outage during init does not hang on loading and keeps the stored session', async () => {
  const { controller, store } = setup({ routes: { '/auth/permissions': () => ({ status: 500, body: null }) } })
  store.save({ accessToken: 'A', refreshToken: 'R', expiresAt: 9e12 })
  await controller.init()
  assert.equal(controller.getState().status, 'signedOut')
  assert.notEqual(store.load(), null)
})

test('logout clears the session, signs out remotely, and later requests carry no token', async () => {
  const { controller, store, log } = setup({ permissions: ADMIN })
  await controller.login('a@x.test', 'good')
  await controller.logout()
  assert.equal(controller.getState().status, 'signedOut')
  assert.equal(controller.getState().notice, null)
  assert.equal(store.load(), null)
  assert.deepEqual(log.signOut, ['A1'])
  assert.equal(await controller.getAccessToken(), null)
})

test('an expired token is refreshed before use (single flight)', async () => {
  let t = 1_000_000
  const { controller, log } = setup({ permissions: ADMIN, now: () => t })
  await controller.login('a@x.test', 'good')
  t += 3_600_000 - 1000 // inside the 60 s skew
  const [a, b] = await Promise.all([controller.getAccessToken(), controller.getAccessToken()])
  assert.equal(log.refresh, 1)
  assert.equal(a, 'A2')
  assert.equal(b, 'A2')
})

test('a 401 mid-session refreshes and retries transparently', async () => {
  let first = true
  const { controller, api, log } = setup({
    permissions: ADMIN,
    routes: { '/admin/dashboard': () => (first ? ((first = false), { status: 401, body: envelope('unauthorized', 'x') }) : { status: 200, body: { ok: 1 } }) },
  })
  await controller.login('a@x.test', 'good')
  assert.deepEqual(await api.get('/admin/dashboard'), { ok: 1 })
  assert.equal(log.refresh, 1)
  assert.equal(controller.getState().status, 'signedIn')
})

test('session expiry: when refresh cannot save the request the admin is signed out with a notice', async () => {
  const { controller, api, store } = setup({
    permissions: ADMIN,
    routes: { '/admin/dashboard': () => ({ status: 401, body: envelope('unauthorized', 'x') }) },
  })
  await controller.login('a@x.test', 'good')
  await assert.rejects(api.get('/admin/dashboard'), (e) => e.status === 401)
  const state = controller.getState()
  assert.equal(state.status, 'signedOut')
  assert.equal(state.notice.kind, NOTICE.EXPIRED)
  assert.equal(store.load(), null)
})

test('losing admin rights mid-session (403 admin_required) signs out; other 403s do not', async () => {
  const { controller, api } = setup({
    permissions: ADMIN,
    routes: {
      '/admin/dashboard': () => ({ status: 403, body: envelope('admin_required', 'no') }),
      '/admin/users/1': () => ({ status: 403, body: envelope('cannot_modify_self', 'no') }),
    },
  })
  await controller.login('a@x.test', 'good')
  await assert.rejects(api.patch('/admin/users/1', {}))
  assert.equal(controller.getState().status, 'signedIn')
  await assert.rejects(api.get('/admin/dashboard'))
  assert.equal(controller.getState().status, 'signedOut')
  assert.equal(controller.getState().notice.kind, NOTICE.FORBIDDEN)
})
