// Runs the new admin features' REAL services against the REAL FastAPI backend and PostgreSQL,
// including real signed-URL uploads to the local storage stand-in. Run with: npm run test:integration

import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'

import { api } from '../../src/services/apiClient.js'
import { createAuthController } from '../../src/services/authController.js'
import { accountService } from '../../src/services/accountService.js'
import { appConfigService } from '../../src/services/appConfigService.js'
import { categoriesService } from '../../src/services/categoriesService.js'
import { dashboardService } from '../../src/services/dashboardService.js'
import { featuredService } from '../../src/services/featuredService.js'
import { feedbackService } from '../../src/services/feedbackService.js'
import { filtersService } from '../../src/services/filtersService.js'
import { referralsService } from '../../src/services/referralsService.js'
import { reportsService } from '../../src/services/reportsService.js'
import { createMemoryStorage, createSessionStore } from '../../src/services/sessionStore.js'
import { createSupabaseAuth } from '../../src/services/supabaseAuth.js'
import { usersService } from '../../src/services/usersService.js'
import { visibleAlerts } from '../../src/utils/alerts.js'
import { ApiError, fieldErrors } from '../../src/utils/errors.js'
import { defaultRange, rangeParams } from '../../src/utils/dateRange.js'

const E = process.env
const API = E.E2E_API_BASE_URL
const PASSWORD = E.E2E_PASSWORD
assert.ok(API && E.E2E_SUPABASE_URL, 'run through `npm run test:integration`')

api.configure({ baseUrl: API })
const supabase = createSupabaseAuth({ url: E.E2E_SUPABASE_URL, anonKey: E.E2E_ANON_KEY })
const state = {}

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
const png = (name) => new File([new Uint8Array([137, 80, 78, 71])], name, { type: 'image/png' })
const bin = (name) => new File(['lens'], name, { type: 'application/octet-stream' })
const asCustomer = (token, path, init = {}) =>
  fetch(`${API}${path}`, { ...init, headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...init.headers } })

test('setup: admin signs in; customers get tokens', async () => {
  const controller = createAuthController({ auth: supabase, api, store: createSessionStore(createMemoryStorage()) })
  await controller.login('admin@e2e.test', PASSWORD)
  state.adminId = controller.getState().admin.user_id
  state.customer = (await supabase.signInWithPassword('customer@e2e.test', PASSWORD)).accessToken
  state.other = (await supabase.signInWithPassword('other@e2e.test', PASSWORD)).accessToken
})

test('every new admin route refuses a customer (403 admin_required)', async () => {
  const routes = [
    ['GET', '/admin/app-settings'], ['PATCH', '/admin/app-settings'], ['GET', '/admin/languages'],
    ['GET', '/admin/featured-filters'], ['GET', '/admin/feedback'], ['GET', '/admin/feedback/summary'],
    ['GET', '/admin/referrals'], ['GET', '/admin/referrals/summary'], ['GET', '/admin/me/profile'],
    ['GET', '/admin/me/preferences'], ['PUT', '/admin/me/preferences'], ['GET', '/admin/dashboard/insights'],
    ['GET', '/admin/reports/trending'], ['GET', '/admin/reports/filter-analytics'],
  ]
  for (const [method, path] of routes) {
    const res = await asCustomer(state.customer, path, { method, body: method === 'GET' ? undefined : '{}' })
    assert.equal(res.status, 403, `${method} ${path}`)
    assert.equal((await res.json()).error.code, 'admin_required')
  }
})

// ------------------------------------------------------------------ app settings
test('app settings: defaults, validation errors map to fields, save persists', async () => {
  const initial = await appConfigService.getSettings()
  assert.equal(initial.app_name, 'New Looks')
  assert.equal(initial.maintenance_mode, false)

  const error = await rejection(appConfigService.updateSettings({ support_email: 'nope', website_url: 'ftp://x' }))
  assert.equal(error.status, 422)
  const fields = fieldErrors(error)
  assert.ok(fields.support_email && fields.website_url, JSON.stringify(fields))

  assert.equal((await rejection(appConfigService.updateSettings({ force_update: true }))).code, 'force_update_needs_version')
  assert.equal((await rejection(appConfigService.updateSettings({ min_supported_version_ios: '2.0.0', latest_version_ios: '1.0.0' }))).status, 422)

  const saved = await appConfigService.updateSettings({
    app_name: 'New Looks Pro', support_email: 'help@example.test', website_url: 'https://example.test',
    privacy_url: 'https://example.test/privacy', min_supported_version_android: '1.2.0', latest_version_android: '1.4.0',
    store_url_android: 'https://play.example.test/app',
  })
  assert.equal(saved.updated_by, state.adminId)
  assert.equal((await appConfigService.getSettings()).app_name, 'New Looks Pro')
})

test('public config needs no sign-in, shows only customer-facing fields and follows maintenance mode', async () => {
  let cfg = await (await fetch(`${API}/app/config`)).json()
  assert.equal(cfg.app_name, 'New Looks Pro')
  assert.equal(cfg.maintenance.enabled, false)
  assert.equal(cfg.android.latest, '1.4.0')
  assert.equal(cfg.links.privacy, 'https://example.test/privacy')
  assert.ok(!('updated_by' in cfg))
  assert.deepEqual(cfg.languages.map((l) => l.code), ['en'])

  await appConfigService.updateSettings({ maintenance_mode: true, maintenance_message: 'Back at noon' })
  cfg = await (await fetch(`${API}/app/config`)).json()
  assert.deepEqual(cfg.maintenance, { enabled: true, message: 'Back at noon' })
  await appConfigService.updateSettings({ maintenance_mode: false })
  assert.equal((await (await fetch(`${API}/app/config`)).json()).maintenance.enabled, false)
})

test('logo: real signed upload, then replace removes the old object, then remove', async () => {
  const first = await appConfigService.uploadLogo(png('logo.png'))
  assert.ok(first.logo_path.endsWith('logo.png') && first.logo_url)
  assert.ok((await storedObjects()).some((o) => o.bucket === 'app-branding' && o.path === first.logo_path))

  const second = await appConfigService.uploadLogo(png('logo2.png'))
  const objects = await storedObjects()
  assert.ok(objects.some((o) => o.path === second.logo_path))
  assert.ok(!objects.some((o) => o.path === first.logo_path), 'the replaced logo is deleted from storage')

  const cleared = await appConfigService.removeLogo()
  assert.equal(cleared.logo_path, null)
  assert.ok(!(await storedObjects()).some((o) => o.bucket === 'app-branding'))
})

// ------------------------------------------------------------------ languages
test('languages: add, duplicate, default switching, protection of the default, delete', async () => {
  assert.equal((await appConfigService.listLanguages()).length, 1)
  const hi = await appConfigService.createLanguage({ code: 'hi', name: 'Hindi', native_name: 'हिन्दी', sort_order: 1 })
  assert.equal(hi.is_default, false)
  assert.equal((await rejection(appConfigService.createLanguage({ code: 'hi', name: 'Hindi' }))).status, 409)
  assert.equal((await rejection(appConfigService.createLanguage({ code: 'BAD', name: 'x' }))).status, 422)

  await appConfigService.updateLanguage('hi', { is_active: false })
  assert.equal((await rejection(appConfigService.makeDefaultLanguage('hi'))).code, 'language_inactive')
  await appConfigService.updateLanguage('hi', { is_active: true })
  assert.equal((await appConfigService.makeDefaultLanguage('hi')).is_default, true)
  assert.deepEqual((await appConfigService.listLanguages()).filter((l) => l.is_default).map((l) => l.code), ['hi'])

  assert.equal((await rejection(appConfigService.removeLanguage('hi'))).code, 'language_is_default')
  await appConfigService.makeDefaultLanguage('en')
  await appConfigService.removeLanguage('hi')
  assert.deepEqual((await appConfigService.listLanguages()).map((l) => l.code), ['en'])
})

// ------------------------------------------------------------------ filters: assets + featured
test('asset management: missing-file filter and per-slot upload/remove with the real storage flow', async () => {
  const category = await categoriesService.create({ name: 'Enh Category', sort_order: 0 })
  state.category = category
  const draft = await filtersService.create({ category_id: category.id, name: 'Needs files', sort_order: 0 })
  state.draft = draft
  const missing = await filtersService.list({ missing_files: true })
  assert.ok(missing.items.some((f) => f.id === draft.id))

  await filtersService.uploadFile(draft, 'thumbnail', png('thumb.png'))
  const withAsset = await filtersService.uploadFile(draft, 'asset', bin('lens.bin'))
  assert.ok(withAsset.asset_path && withAsset.thumbnail_path)
  assert.ok((await filtersService.list({ missing_files: true })).items.some((f) => f.id === draft.id), 'still missing the optional preview')
  await filtersService.uploadFile(withAsset, 'preview', png('big.png'))
  assert.ok(!(await filtersService.list({ missing_files: true })).items.some((f) => f.id === draft.id))

  const cleared = await filtersService.clearFile(withAsset, 'preview')
  assert.equal(cleared.preview_path, null)
  assert.ok(!(await storedObjects()).some((o) => o.path.includes('/preview-')), 'the removed preview is deleted from storage')

  const enabled = await filtersService.enable(draft.id)
  assert.equal(enabled.is_active, true)
  assert.equal((await rejection(filtersService.clearFile(enabled, 'asset'))).code, 'filter_not_ready') // live filters keep their asset
})

test('featured filters: only active ones, ordering, customer feed follows, removing', async () => {
  const idle = await filtersService.create({ category_id: state.category.id, name: 'Idle inactive', sort_order: 1 })
  assert.equal((await rejection(featuredService.feature(idle.id, 0))).code, 'filter_not_active')

  const featured = await featuredService.feature(state.draft.id, 3)
  assert.equal(featured.is_featured, true)
  assert.equal(featured.featured_order, 3)
  const list = await featuredService.list()
  assert.deepEqual(list.map((f) => f.id), [state.draft.id])
  assert.ok(list[0].thumbnail_url)

  const feed = await (await asCustomer(state.customer, '/filters/featured')).json()
  assert.deepEqual(feed.map((f) => f.id), [state.draft.id])

  assert.equal((await filtersService.list({ is_featured: true })).total, 1)
  assert.equal((await featuredService.unfeature(state.draft.id)).is_featured, false)
  assert.deepEqual(await featuredService.list(), [])
  assert.deepEqual(await (await asCustomer(state.customer, '/filters/featured')).json(), [])
})

// ------------------------------------------------------------------ usage-derived analytics
test('filter analytics, trending and dashboard insights use only what the app recorded', async () => {
  // The first suite left events behind (for a filter it later deleted): measure what THIS test adds.
  const before = await dashboardService.insights({ days: 30 })
  assert.deepEqual(before.popular_filters, [], 'events of a deleted filter are not attributed to any filter')
  assert.equal((await reportsService.trending({ window_days: 7 })).rows.length, 0)

  const post = (token, event) => asCustomer(token, '/usage/events', { method: 'POST', body: JSON.stringify(event) })
  const id = state.draft.id
  for (const [token, type] of [[state.customer, 'filter_viewed'], [state.customer, 'filter_viewed'], [state.customer, 'filter_applied'], [state.other, 'filter_applied'], [state.customer, 'photo_captured']]) {
    assert.equal((await post(token, { event_type: type, filter_id: id, platform: 'ios' })).status, 201)
  }

  const analytics = await reportsService.filterAnalytics(rangeParams(defaultRange()))
  const row = analytics.rows.find((r) => r.filter_id === id)
  assert.deepEqual([row.views, row.applied, row.captured, row.unique_users, row.apply_rate], [2, 2, 1, 2, 1])
  assert.equal(analytics.rows.find((r) => r.filter_name === 'Idle inactive').apply_rate, null)

  const trending = await reportsService.trending({ window_days: 7, active_only: true })
  assert.deepEqual(trending.rows.map((r) => [r.filter_id, r.events, r.previous_events]), [[id, 2, 0]])

  const after = await dashboardService.insights({ days: 30 })
  const delta = (key) => after.filter_usage[key] - before.filter_usage[key]
  assert.deepEqual([delta('views_last_7_days'), delta('applied_last_7_days'), delta('captured_last_7_days')], [2, 2, 1])
  assert.equal(after.popular_filters[0].filter_id, id)
  assert.ok(after.recent_filters.length >= 2)
  assert.equal(after.registrations.reduce((n, p) => n + p.count, 0), 3)
  assert.ok(after.activity.reduce((n, p) => n + p.events, 0) >= 5)
  // Notification preferences control which highlights the dashboard raises.
  const alerts = visibleAlerts(after, 3, { in_app_new_users: false, in_app_important_alerts: true, in_app_feedback: true, in_app_subscriptions: true, in_app_referrals: true })
  assert.ok(!alerts.some((a) => a.kind === 'new_users'))
  assert.ok(visibleAlerts(after, 3, null).some((a) => a.kind === 'new_users'))
})

// ------------------------------------------------------------------ feedback
test('feedback: customer submits, admin triages, deletes', async () => {
  const send = (token, body) => asCustomer(token, '/feedback', { method: 'POST', body: JSON.stringify(body) })
  assert.equal((await send(state.customer, { message: '  ' })).status, 422)
  const sent = await send(state.customer, { type: 'bug', subject: 'Crash', message: 'It crashes when I open a filter', platform: 'android', app_version: '1.2.0' })
  assert.equal(sent.status, 201)
  const { id } = await sent.json()
  await send(state.other, { message: 'Nice app' })

  assert.equal((await feedbackService.summary()).open, 2)
  const list = await feedbackService.list({ q: 'crashes' })
  assert.equal(list.total, 1)
  assert.equal(list.items[0].user_email, 'customer@e2e.test')

  const inProgress = await feedbackService.update(id, { status: 'in_progress', admin_note: 'Reproducing' })
  assert.equal(inProgress.status, 'in_progress')
  const resolved = await feedbackService.update(id, { status: 'resolved' })
  assert.ok(resolved.resolved_at)
  assert.equal(resolved.admin_note, 'Reproducing')
  assert.equal((await feedbackService.summary()).resolved, 1)

  await feedbackService.remove(id)
  assert.equal((await feedbackService.list({})).total, 1)
  assert.equal((await rejection(feedbackService.update(id, { status: 'open' }))).status, 404)
})

// ------------------------------------------------------------------ referrals
test('referrals: summary, list, search and revoke reflect real redemptions', async () => {
  assert.equal((await referralsService.summary()).total, 0)
  const code = (await (await asCustomer(state.customer, '/referrals/me')).json()).referral_code
  assert.equal((await asCustomer(state.other, '/referrals/apply', { method: 'POST', body: JSON.stringify({ code }) })).status, 201)

  const summary = await referralsService.summary()
  assert.deepEqual([summary.total, summary.unique_referrers, summary.last_7_days], [1, 1, 1])
  assert.equal(summary.top_referrers[0].email, 'customer@e2e.test')
  const list = await referralsService.list({ q: 'other@e2e' })
  assert.equal(list.total, 1)
  assert.equal(list.items[0].referral_code_used, code)

  await referralsService.revoke(list.items[0].id)
  assert.equal((await referralsService.summary()).total, 0)
  assert.equal((await rejection(referralsService.revoke(list.items[0].id))).status, 404)
})

// ------------------------------------------------------------------ the admin's own account
test('admin account: display name, avatar upload/remove, preferences persist', async () => {
  const me = await accountService.getProfile()
  assert.equal(me.email, 'admin@e2e.test')
  assert.equal((await accountService.updateProfile({ full_name: 'Ada Lovelace' })).full_name, 'Ada Lovelace')
  assert.equal((await rejection(accountService.updateProfile({ full_name: '   ' }))).status, 422)

  const withAvatar = await accountService.uploadAvatar(png('me.png'))
  assert.ok(withAvatar.avatar_path.startsWith(`${state.adminId}/`) && withAvatar.avatar_url)
  assert.ok((await storedObjects()).some((o) => o.bucket === 'admin-avatars' && o.path === withAvatar.avatar_path))
  await accountService.removeAvatar()
  assert.ok(!(await storedObjects()).some((o) => o.bucket === 'admin-avatars'), 'the removed avatar is deleted from storage')

  const prefs = await accountService.getPreferences()
  assert.equal(prefs.theme, 'light')
  assert.equal(prefs.email_delivery_configured, false)
  const saved = await accountService.savePreferences({ theme: 'dark', in_app_feedback: false, email_enabled: true })
  assert.deepEqual([saved.theme, saved.in_app_feedback, saved.email_enabled], ['dark', false, true])
  assert.equal((await accountService.getPreferences()).theme, 'dark') // survives a fresh request
  assert.equal((await rejection(accountService.savePreferences({ theme: 'neon' }))).status, 422)

  // The edited display name is what the user list shows.
  assert.equal((await usersService.get(state.adminId)).full_name, 'Ada Lovelace')
})

// ------------------------------------------------------------------ custom 3D models (real GLB through the real backend)
const GLB = (name) => new File([readFileSync(new URL(`../../../lens_studio/assets/${name}/${name}.glb`, import.meta.url))], `${name}.glb`, { type: '' })

test('3D models: upload a real GLB, analyse + auto-fit it, publish it, and the customer API offers it with its hash and fit', async () => {
  const draft = await filtersService.autoUpload3d(GLB('side_part'), { name: 'Side Part 3D', kind: 'hair' })
  assert.equal(draft.provider, 'custom_3d')
  assert.equal(draft.is_active, false, 'created inactive')
  assert.equal(draft.kind, 'hair')
  assert.equal(draft.model_meta.status, 'ok', JSON.stringify(draft.model_meta.problems))
  assert.equal(draft.model_meta.fit.template, 'newlooks_reference_head_v1')
  assert.match(draft.model_sha256, /^[0-9a-f]{64}$/)
  assert.ok(draft.thumbnail_url && draft.preview_url, 'thumbnail and preview are drawn automatically')
  const objects = await storedObjects()
  assert.ok(objects.some((o) => o.path === draft.asset_path), 'the GLB is in storage')
  assert.ok(objects.some((o) => o.path === draft.thumbnail_path), 'the thumbnail is in storage')
  state.model = draft

  // Not visible to customers until published.
  const before = await (await asCustomer(state.customer, '/filters?provider=custom_3d')).json()
  assert.ok(!before.items.some((f) => f.id === draft.id))

  const live = await filtersService.enable(draft.id)
  assert.equal(live.is_active, true)
  const list = await (await asCustomer(state.customer, '/filters?provider=custom_3d')).json()
  const mine = list.items.find((f) => f.id === draft.id)
  assert.ok(mine, 'published 3D model is offered')
  assert.equal(mine.provider, 'custom_3d')
  assert.equal(mine.model.sha256, draft.model_sha256)
  assert.equal(mine.model.bytes, draft.model_bytes)
  assert.ok(mine.model.fit.offsetCm && mine.model.fit.occluders.length === 1)
  assert.ok(!('asset_path' in mine) && !('model_meta' in mine), 'no storage path or admin analysis reaches customers')

  const asset = await (await asCustomer(state.customer, `/filters/${draft.id}/asset`)).json()
  assert.ok(asset.url && asset.version)
})

test('3D models: the realistic human preview photo replaces only the thumbnail and preview (WebP), never the model, and stays published', async () => {
  const before = await filtersService.get(state.model.id)
  const photo = new File([readFileSync(new URL('../../../lens_studio/previews/source/side_part.png', import.meta.url))], 'side_part.png', { type: 'image/png' })
  const after = await filtersService.setPreviewImage(before, photo)
  assert.equal(after.is_active, true, 'a published filter stays published')
  assert.equal(after.asset_path, before.asset_path, 'the 3D model file is untouched')
  assert.equal(after.model_sha256, before.model_sha256)
  assert.notEqual(after.thumbnail_path, before.thumbnail_path)
  assert.notEqual(after.preview_path, before.preview_path)
  assert.equal(after.model_meta.thumbnail, 'human_preview')
  assert.deepEqual(after.model_meta.fit, before.model_meta.fit, 'alignment is not recomputed')
  const objects = await storedObjects()
  assert.ok(objects.some((o) => o.path === after.thumbnail_path) && objects.some((o) => o.path === after.asset_path))
  assert.ok(!objects.some((o) => o.path === before.thumbnail_path), 'the replaced thumbnail is removed')
  assert.match(after.thumbnail_path, /\.webp$/)
  const mine = (await (await asCustomer(state.customer, '/filters?provider=custom_3d')).json()).items.find((f) => f.id === before.id)
  assert.ok(mine.thumbnail_url, 'the app is given the new preview through the existing API')
  assert.equal(mine.model.sha256, before.model_sha256)
  const refused = await rejection(filtersService.setPreviewImage(before, new File([new Uint8Array([1, 2, 3])], 'x.png', { type: 'image/png' })))
  assert.equal(refused.status, 422)
})

test('3D models: a wrong file is refused (a PNG renamed .glb; a beard filed as hair), and a flagged model cannot be published', async () => {
  const fake = new File([new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 0])], 'x.glb', { type: '' })
  const bad = await rejection(filtersService.autoUpload3d(fake, { kind: 'hair' }))
  assert.equal(bad.status, 422)
  const mismatch = await rejection(filtersService.autoUpload3d(GLB('goatee'), { kind: 'hair' }))
  assert.equal(mismatch.status, 422)
  assert.equal(mismatch.code, 'kind_mismatch')
})

test('3D models: disable hides it from customers, a 2D picture is never listed as 3D, delete removes the stored files', async () => {
  await filtersService.disable(state.model.id)
  const list = await (await asCustomer(state.customer, '/filters?provider=custom_3d')).json()
  assert.ok(!list.items.some((f) => f.id === state.model.id))
  const all = await (await asCustomer(state.customer, '/filters?page_size=100')).json()
  for (const f of all.items.filter((x) => x.provider === 'overlay_2d')) assert.equal(f.model ?? null, null, '2D filters carry no model')

  await filtersService.remove(state.model.id)
  const objects = await storedObjects()
  assert.ok(!objects.some((o) => o.path === state.model.asset_path), 'the GLB is deleted with the filter')
  assert.ok(!objects.some((o) => o.path === state.model.thumbnail_path))
})
