// Runs the admin panel's REAL service layer, API client and auth controller against the REAL
// FastAPI backend and a real PostgreSQL (see run_against_local_backend.py). Only Supabase Auth
// and Supabase Storage are local stand-ins. Run with: npm run test:integration

import assert from 'node:assert/strict'
import { test } from 'node:test'

import { api } from '../../src/services/apiClient.js'
import { createAuthController, NOTICE } from '../../src/services/authController.js'
import { categoriesService, listAllCategories } from '../../src/services/categoriesService.js'
import { dashboardService } from '../../src/services/dashboardService.js'
import { filtersService, saveFilterWithFiles } from '../../src/services/filtersService.js'
import { notificationsService } from '../../src/services/notificationsService.js'
import { plansService } from '../../src/services/plansService.js'
import { reportsService } from '../../src/services/reportsService.js'
import { createMemoryStorage, createSessionStore } from '../../src/services/sessionStore.js'
import { subscriptionsService } from '../../src/services/subscriptionsService.js'
import { createSupabaseAuth } from '../../src/services/supabaseAuth.js'
import { usersService } from '../../src/services/usersService.js'
import { ApiError, fieldErrors } from '../../src/utils/errors.js'
import { defaultRange, rangeParams } from '../../src/utils/dateRange.js'

const E = process.env
const API = E.E2E_API_BASE_URL
const PASSWORD = E.E2E_PASSWORD
assert.ok(API && E.E2E_SUPABASE_URL, 'run through `npm run test:integration`')

api.configure({ baseUrl: API })
const supabase = createSupabaseAuth({ url: E.E2E_SUPABASE_URL, anonKey: E.E2E_ANON_KEY })

function newController(store = createSessionStore(createMemoryStorage())) {
  return { controller: createAuthController({ auth: supabase, api, store }), store }
}

async function signedInAdmin() {
  const ctx = newController()
  await ctx.controller.login('admin@e2e.test', PASSWORD)
  return ctx
}

async function rejection(promise) {
  try {
    await promise
  } catch (error) {
    assert.ok(error instanceof ApiError, `expected ApiError, got ${error}`)
    return error
  }
  assert.fail('expected the call to be rejected')
}

const storedObjects = async () => (await fetch(`${E.E2E_STORAGE_URL}/_objects`)).json()
const file = (name, content) => new File([content], name, { type: 'application/octet-stream' })

const state = {}

// ------------------------------------------------------------------ authentication
test('requests without a token are rejected with the backend error envelope', async () => {
  api.configure({ getAccessToken: async () => null })
  const error = await rejection(api.get('/admin/dashboard'))
  assert.equal(error.status, 401)
  assert.equal(typeof error.code, 'string')
})

test('CORS: the admin dev origin may call the API; an unknown origin may not', async () => {
  const ask = (origin) =>
    fetch(`${API}/admin/dashboard`, {
      method: 'OPTIONS',
      headers: { Origin: origin, 'Access-Control-Request-Method': 'GET', 'Access-Control-Request-Headers': 'authorization' },
    })
  assert.equal((await ask('http://localhost:5173')).headers.get('access-control-allow-origin'), 'http://localhost:5173')
  assert.equal((await ask('http://evil.example')).headers.get('access-control-allow-origin'), null)
})

test('invalid credentials are rejected with a friendly message', async () => {
  const { controller, store } = newController()
  await controller.init() // the app always runs init() first
  const error = await rejection(controller.login('admin@e2e.test', 'wrong-password'))
  assert.equal(error.code, 'invalid_credentials')
  assert.equal(error.message, 'Incorrect email or password.')
  assert.equal(controller.getState().status, 'signedOut')
  assert.equal(store.load(), null)
})

test('a customer account cannot sign in to the admin panel (FastAPI verifies the role)', async () => {
  const { controller, store } = newController()
  await controller.init()
  const error = await rejection(controller.login('customer@e2e.test', PASSWORD))
  assert.equal(error.status, 403)
  assert.equal(controller.getState().status, 'signedOut')
  assert.equal(controller.getState().notice.kind, NOTICE.FORBIDDEN)
  assert.equal(store.load(), null)
})

test('a customer token is refused by every /admin route (403 admin_required)', async () => {
  const customer = await supabase.signInWithPassword('customer@e2e.test', PASSWORD)
  state.customerToken = customer.accessToken
  for (const path of ['/admin/dashboard', '/admin/users', '/admin/filters', '/admin/notifications']) {
    const res = await fetch(`${API}${path}`, { headers: { Authorization: `Bearer ${customer.accessToken}` } })
    assert.equal(res.status, 403, path)
    assert.equal((await res.json()).error.code, 'admin_required')
  }
})

test('an admin signs in, the session persists across a reload, and logout ends it', async () => {
  const { controller, store } = await signedInAdmin()
  const s = controller.getState()
  assert.equal(s.status, 'signedIn')
  assert.equal(s.admin.is_admin, true)
  assert.equal(s.email, 'admin@e2e.test')
  state.adminId = s.admin.user_id
  assert.notEqual(store.load(), null)

  // "reload": a brand-new controller restores the stored session and re-verifies with FastAPI.
  const { controller: reloaded } = newController(store)
  await reloaded.init()
  assert.equal(reloaded.getState().status, 'signedIn')
  assert.ok((await dashboardService.get()).generated_at)

  await reloaded.logout()
  assert.equal(reloaded.getState().status, 'signedOut')
  assert.equal(store.load(), null)
  assert.equal((await rejection(dashboardService.get())).status, 401)
})

test('a stored session with an expired access token is refreshed transparently', async () => {
  const live = await supabase.signInWithPassword('admin@e2e.test', PASSWORD)
  const store = createSessionStore(createMemoryStorage())
  store.save({ ...live, accessToken: 'expired.or.garbage', expiresAt: Date.now() + 3_600_000 })
  const { controller } = newController(store)
  await controller.init()
  assert.equal(controller.getState().status, 'signedIn')
  assert.notEqual(store.load().accessToken, 'expired.or.garbage')
})

test('session expiry: an unusable session ends with the "expired" notice', async () => {
  const store = createSessionStore(createMemoryStorage())
  store.save({ accessToken: 'garbage', refreshToken: 'not-a-real-refresh-token', expiresAt: Date.now() + 3_600_000 })
  const { controller } = newController(store)
  await controller.init()
  const s = controller.getState()
  assert.equal(s.status, 'signedOut')
  assert.equal(s.notice.kind, NOTICE.EXPIRED)
  assert.equal(store.load(), null)
})

// ------------------------------------------------------------------ categories
test('categories: create, validate, edit, disable/enable, list and filter', async () => {
  state.admin = await signedInAdmin()

  const invalid = await rejection(categoriesService.create({ name: '', sort_order: 0 }))
  assert.equal(invalid.status, 422)
  assert.ok(fieldErrors(invalid).name)

  state.faces = await categoriesService.create({ name: 'Faces', description: 'Face filters', sort_order: 1 })
  state.empty = await categoriesService.create({ name: 'Seasonal', sort_order: 2 })
  assert.equal(state.faces.filter_count, 0)
  assert.equal((await rejection(categoriesService.create({ name: 'Faces' }))).status, 409)

  const edited = await categoriesService.update(state.faces.id, { description: 'Updated' })
  assert.equal(edited.description, 'Updated')
  assert.equal((await categoriesService.disable(state.faces.id)).is_active, false)
  assert.equal((await categoriesService.list({ is_active: false })).total, 1)
  assert.equal((await categoriesService.enable(state.faces.id)).is_active, true)
  assert.equal((await listAllCategories()).length, 2)
})

// ------------------------------------------------------------------ filters
test('filters: created inactive; cannot be enabled without an asset and thumbnail', async () => {
  state.filter = await filtersService.create({ category_id: state.faces.id, name: 'Dog Ears', description: 'Classic', sort_order: 1 })
  assert.equal(state.filter.is_active, false)
  const error = await rejection(filtersService.enable(state.filter.id))
  assert.equal(error.status, 422)
  assert.equal(error.code, 'filter_not_ready')
})

test('filters: upload thumbnail + asset through the signed-URL flow, then enable', async () => {
  const { filter, failures } = await saveFilterWithFiles({
    id: state.filter.id,
    body: { name: 'Dog Ears' },
    files: { thumbnail: file('thumb.png', 'PNGDATA'), asset: file('dog.bin', 'ASSET-BYTES-1') },
  })
  assert.deepEqual(failures, [])
  assert.match(filter.thumbnail_path, new RegExp(`^${state.filter.id}/thumbnail-`))
  assert.match(filter.asset_path, new RegExp(`^${state.filter.id}/asset-`))
  assert.ok(filter.thumbnail_url, 'a signed thumbnail URL is returned for the list')
  const stored = await storedObjects()
  assert.equal(stored.length, 2)
  assert.equal(stored.find((o) => o.path === filter.asset_path).size, 'ASSET-BYTES-1'.length)
  state.filter = filter

  assert.equal((await filtersService.enable(filter.id)).is_active, true)
})

test('filters: replacing the asset removes the old stored object', async () => {
  const oldPath = state.filter.asset_path
  const { filter, failures } = await saveFilterWithFiles({ id: state.filter.id, body: {}, files: { asset: file('dog-v2.bin', 'ASSET-V2') } })
  assert.deepEqual(failures, [])
  assert.notEqual(filter.asset_path, oldPath)
  const paths = (await storedObjects()).map((o) => o.path)
  assert.ok(paths.includes(filter.asset_path))
  assert.ok(!paths.includes(oldPath))
  state.filter = filter
})

test('filters: an upload failure keeps the saved filter and reports the failed file', async () => {
  // Wrong upload target => the stand-in storage rejects the PUT.
  const broken = await saveFilterWithFiles(
    { id: state.filter.id, body: {}, files: { preview: file('p.png', 'x') } },
    { fetchImpl: async () => ({ ok: false, status: 403 }) },
  )
  assert.equal(broken.failures.length, 1)
  assert.equal(broken.failures[0].kind, 'preview')
  assert.equal(broken.failures[0].error.code, 'upload_failed')
  assert.equal(broken.filter.id, state.filter.id)
})

test('filters: list with search, category, status and pagination', async () => {
  for (const name of ['Cat Whiskers', 'Crown', 'Dog Nose']) {
    await filtersService.create({ category_id: state.faces.id, name, sort_order: 5 })
  }
  assert.equal((await filtersService.list({ page_size: 100 })).total, 4)
  assert.equal((await filtersService.list({ q: 'dog' })).total, 2)
  assert.equal((await filtersService.list({ is_active: true })).total, 1)
  assert.equal((await filtersService.list({ is_active: false })).total, 3)
  assert.equal((await filtersService.list({ category_id: state.empty.id })).total, 0)
  const first = await filtersService.list({ page: 1, page_size: 3 })
  const second = await filtersService.list({ page: 2, page_size: 3 })
  assert.equal(first.items.length, 3)
  assert.equal(second.items.length, 1)
  assert.equal(first.total, 4)
  assert.equal((await categoriesService.get(state.faces.id)).filter_count, 4)
})

test('filters: edit and move to another category; non-empty category cannot be deleted', async () => {
  const moved = await filtersService.update(state.filter.id, { category_id: state.empty.id, name: 'Dog Ears 2' })
  assert.equal(moved.category_id, state.empty.id)
  const error = await rejection(categoriesService.remove(state.empty.id))
  assert.equal(error.status, 409)
  assert.equal(error.code, 'category_not_empty')
  state.filter = await filtersService.update(state.filter.id, { category_id: state.faces.id })
})

// ------------------------------------------------------------------ users
test('users: list, search, role filter, details', async () => {
  assert.equal((await usersService.list({})).total, 3)
  assert.equal((await usersService.list({ q: 'casey' })).total, 1)
  assert.equal((await usersService.list({ role: 'admin' })).total, 1)
  const customer = (await usersService.list({ q: 'casey' })).items[0]
  state.customerId = customer.id
  assert.equal('password' in customer, false)
  const detail = await usersService.get(customer.id)
  assert.equal(detail.email, 'customer@e2e.test')
  assert.equal(detail.current_subscription, null)
  assert.equal(typeof detail.registered_devices, 'number')
})

test('users: disable and re-enable a customer; own account is protected', async () => {
  assert.equal((await usersService.update(state.customerId, { is_active: false })).is_active, false)
  assert.equal((await usersService.list({ is_active: false })).total, 1)
  assert.equal((await usersService.update(state.customerId, { is_active: true })).is_active, true)

  const error = await rejection(usersService.update(state.adminId, { role: 'customer' }))
  assert.equal(error.status, 403)
  // An ordinary refusal must NOT sign the admin out.
  assert.equal(state.admin.controller.getState().status, 'signedIn')
})

// ------------------------------------------------------------------ subscriptions
test('plans: validation errors, create, edit, disable/enable', async () => {
  const invalid = await rejection(plansService.create({ name: 'Bad', price_amount: 10, currency_code: 'inr', duration_days: 30 }))
  assert.equal(invalid.status, 422)
  assert.ok(fieldErrors(invalid).currency_code)

  state.plan = await plansService.create({ name: 'Pro Monthly', price_amount: 499, currency_code: 'INR', duration_days: 30, android_product_id: 'pro_monthly', sort_order: 1 })
  assert.equal(state.plan.is_active, true)
  assert.equal((await plansService.update(state.plan.id, { price_amount: 599 })).price_amount, 599)
  assert.equal((await plansService.disable(state.plan.id)).is_active, false)
  assert.equal((await plansService.enable(state.plan.id)).is_active, true)
  assert.equal((await plansService.list({ page_size: 100 })).total, 2)
})

test('subscriptions: manual grant is labelled manual; subscribers list, filters, history', async () => {
  const grant = await subscriptionsService.grantManual({ user_id: state.customerId, plan_id: state.plan.id })
  state.grant = grant
  assert.equal(grant.source, 'manual')
  assert.equal(grant.store_transaction_id, null)
  assert.equal(grant.is_valid, true)
  assert.equal((await subscriptionsService.list({ only_valid: true })).total, 2)
  assert.equal((await subscriptionsService.list({ user_id: state.customerId })).total, 1)
  assert.equal((await subscriptionsService.list({ status: 'active', plan_id: state.plan.id })).total, 1)

  const ghost = await rejection(subscriptionsService.grantManual({ user_id: '00000000-0000-4000-8000-000000000000', plan_id: state.plan.id }))
  assert.equal(ghost.status, 404)
})

test('subscriptions: admins cannot extend or reactivate a store purchase, only cancel it', async () => {
  const id = E.E2E_STORE_SUBSCRIPTION_ID
  const detail = await subscriptionsService.get(id)
  assert.equal(detail.source, 'store')
  for (const body of [{ expires_at: '2099-01-01T00:00:00Z' }, { status: 'active' }]) {
    const error = await rejection(subscriptionsService.update(id, body))
    assert.equal(error.code, 'store_subscription_locked')
  }
  // Manual grants remain adjustable.
  const extended = await subscriptionsService.update(state.grant.id, { expires_at: '2099-01-01T00:00:00Z' })
  assert.equal(extended.expires_at.startsWith('2099-01-01'), true)
  assert.equal((await subscriptionsService.update(id, { status: 'cancelled' })).status, 'cancelled')
})

// ------------------------------------------------------------------ notifications
test('notifications: create a draft, list it, and honestly report that no push provider is configured', async () => {
  const invalid = await rejection(notificationsService.create({ title: '', body: 'x' }))
  assert.equal(invalid.status, 422)

  const draft = await notificationsService.create({ title: 'New filters', body: 'Ten new filters are live!' })
  assert.equal(draft.sent_at, null)
  assert.equal(draft.deliveries.recipients, 0)

  const error = await rejection(notificationsService.send(draft.id, { type: 'all' }))
  assert.equal(error.status, 503)
  assert.equal(error.code, 'push_provider_not_configured')

  // Nothing changed: still a draft, no deliveries recorded as sent.
  const after = await notificationsService.get(draft.id)
  assert.equal(after.sent_at, null)
  assert.equal(after.deliveries.sent, 0)
  assert.equal((await notificationsService.list({})).total, 1)
})

// ------------------------------------------------------------------ reports & dashboard
test('reports: usage, filters, users and downloads reflect events the app really recorded', async () => {
  const post = (event) =>
    fetch(`${API}/usage/events`, { method: 'POST', headers: { Authorization: `Bearer ${state.customerToken}`, 'Content-Type': 'application/json' }, body: JSON.stringify(event) })
  assert.equal((await post({ event_type: 'filter_applied', filter_id: state.filter.id, platform: 'android' })).status, 201)
  assert.equal((await post({ event_type: 'filter_applied', filter_id: state.filter.id, platform: 'android' })).status, 201)
  assert.equal((await post({ event_type: 'app_open', platform: 'android' })).status, 201)

  const range = rangeParams(defaultRange())
  const usage = await reportsService.usage(range)
  assert.equal(usage.total_events, 3)
  assert.equal(usage.unique_users, 1)
  assert.equal((await reportsService.usage({ ...range, event_type: 'filter_applied' })).total_events, 2)
  assert.equal((await reportsService.usage({ ...range, platform: 'ios' })).total_events, 0)

  const byFilter = await reportsService.filters(range)
  assert.equal(byFilter.rows.length, 1)
  assert.equal(byFilter.rows[0].filter_id, state.filter.id)
  assert.equal(byFilter.rows[0].events, 2)

  const users = await reportsService.users(range)
  assert.equal(users.total_registered, 3)
  assert.equal(users.series.reduce((n, p) => n + p.count, 0), 3)

  const before = await reportsService.downloads(range)
  assert.equal(before.total_first_opens, 0)
  assert.equal((await post({ event_type: 'first_open', platform: 'android' })).status, 201)
  const after = await reportsService.downloads(range)
  assert.equal(after.total_first_opens, 1)
  assert.equal(after.data_available, true)
})

test('reports: an invalid date range is rejected by the backend', async () => {
  const error = await rejection(reportsService.usage({ date_from: '2026-02-01', date_to: '2026-01-01' }))
  assert.equal(error.status, 422)
})

test('dashboard: shows real numbers that match what was created', async () => {
  const d = await dashboardService.get()
  assert.equal(d.users.total, 3)
  assert.equal(d.users.admins, 1)
  assert.equal(d.catalog.categories_total, 2)
  assert.equal(d.catalog.filters_total, 4)
  assert.equal(d.catalog.filters_active, 1)
  // the manual grant + the store subscription cancelled above (cancelled subscriptions stay valid until they expire)
  assert.equal(d.subscriptions.active_now, 2)
  assert.ok(Array.isArray(d.subscriptions.by_plan))
  assert.equal(d.usage.events_last_7_days, 4)
  assert.equal(typeof d.downloads.available, 'boolean')
})

// ------------------------------------------------------------------ deletion
test('filters: delete removes the filter and its stored files; category then deletes', async () => {
  const before = (await storedObjects()).length
  assert.ok(before >= 2)
  await filtersService.remove(state.filter.id)
  assert.equal((await rejection(filtersService.get(state.filter.id))).status, 404)
  const left = (await storedObjects()).filter((o) => o.path.startsWith(state.filter.id))
  assert.equal(left.length, 0)

  for (const f of (await filtersService.list({ page_size: 100 })).items) await filtersService.remove(f.id)
  await categoriesService.remove(state.faces.id)
  await categoriesService.remove(state.empty.id)
  assert.equal((await categoriesService.list({})).total, 0)
})
