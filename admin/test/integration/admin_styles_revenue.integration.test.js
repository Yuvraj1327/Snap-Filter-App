// The Hairstyles, Beards & Moustaches and Revenue services of the admin panel, against the REAL FastAPI backend and PostgreSQL
// (and the local storage stand-in). Run with: npm run test:integration

import assert from 'node:assert/strict'
import { deflateSync, crc32 } from 'node:zlib'
import { test } from 'node:test'

import { api } from '../../src/services/apiClient.js'
import { createAuthController } from '../../src/services/authController.js'
import { categoriesService } from '../../src/services/categoriesService.js'
import { filtersService } from '../../src/services/filtersService.js'
import { revenueService } from '../../src/services/revenueService.js'
import { subscriptionsService } from '../../src/services/subscriptionsService.js'
import { beardStylesService, bundledFiltersService, hairstylesService } from '../../src/services/stylesService.js'
import { createMemoryStorage, createSessionStore } from '../../src/services/sessionStore.js'
import { createSupabaseAuth } from '../../src/services/supabaseAuth.js'
import { ApiError } from '../../src/utils/errors.js'
import { defaultRange, rangeParams } from '../../src/utils/dateRange.js'
import { csvCell, transactionsToCsv } from '../../src/utils/revenue.js'
import { publishCheck } from '../../src/utils/styles.js'

const E = process.env
const API = E.E2E_API_BASE_URL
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

// ---- a minimal binary glTF (a few triangles on the New Looks reference head) and a plain PNG portrait ----
function cap(n) {
  const pts = []
  for (let i = 0; i < n; i += 1) {
    const a = (2 * Math.PI * i) / n
    const b = (2 * Math.PI * (i + 1)) / n
    for (const [u, v] of [[a, 0.3], [b, 0.3], [a, 1.7]]) pts.push([0.0789 * Math.sin(v) * Math.cos(u), 0.1163 * Math.cos(v), 0.0961 * Math.sin(v) * Math.sin(u)])
  }
  return pts
}
function chin(n) {
  const pts = []
  for (let i = 0; i < n; i += 1) {
    const a = (Math.PI * i) / n
    const b = (Math.PI * (i + 1)) / n
    for (const [u, y] of [[a, -0.1], [b, -0.1], [a, -0.07]]) pts.push([0.0719 * Math.cos(u), y, 0.012 + 0.0891 * Math.sin(u)])
  }
  return pts
}
function glb(positions, name) {
  const pos = Buffer.alloc(positions.length * 12)
  positions.forEach((p, i) => p.forEach((v, j) => pos.writeFloatLE(v, i * 12 + j * 4)))
  let idx = Buffer.alloc(positions.length * 2)
  positions.forEach((_, i) => idx.writeUInt16LE(i, i * 2))
  const idxBytes = idx.length
  idx = Buffer.concat([idx, Buffer.alloc((4 - (idx.length % 4)) % 4)])
  const bin = Buffer.concat([pos, idx])
  const xs = positions.map((p) => p[0])
  const ys = positions.map((p) => p[1])
  const zs = positions.map((p) => p[2])
  const doc = {
    asset: { version: '2.0' }, scene: 0, scenes: [{ nodes: [0] }], nodes: [{ mesh: 0 }],
    meshes: [{ primitives: [{ attributes: { POSITION: 0 }, indices: 1, material: 0 }] }],
    materials: [{ pbrMetallicRoughness: { baseColorFactor: [0.2, 0.1, 0.05, 1] }, alphaMode: 'BLEND' }],
    accessors: [
      { bufferView: 0, componentType: 5126, count: positions.length, type: 'VEC3', min: [Math.min(...xs), Math.min(...ys), Math.min(...zs)], max: [Math.max(...xs), Math.max(...ys), Math.max(...zs)] },
      { bufferView: 1, componentType: 5123, count: positions.length, type: 'SCALAR' },
    ],
    bufferViews: [{ buffer: 0, byteOffset: 0, byteLength: pos.length, target: 34962 }, { buffer: 0, byteOffset: pos.length, byteLength: idxBytes, target: 34963 }],
    buffers: [{ byteLength: bin.length }],
  }
  let json = Buffer.from(JSON.stringify(doc))
  json = Buffer.concat([json, Buffer.alloc((4 - (json.length % 4)) % 4, 0x20)])
  const head = (len, type) => { const b = Buffer.alloc(8); b.writeUInt32LE(len, 0); b.writeUInt32LE(type, 4); return b }
  const body = Buffer.concat([head(json.length, 0x4e4f534a), json, head(bin.length, 0x004e4942), bin])
  const top = Buffer.alloc(12)
  top.writeUInt32LE(0x46546c67, 0)
  top.writeUInt32LE(2, 4)
  top.writeUInt32LE(12 + body.length, 8)
  return new File([Buffer.concat([top, body])], name, { type: 'model/gltf-binary' })
}
function png(size = 256) {
  const chunk = (type, data) => {
    const len = Buffer.alloc(4); len.writeUInt32BE(data.length)
    const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(Buffer.concat([Buffer.from(type), data])))
    return Buffer.concat([len, Buffer.from(type), data, crc])
  }
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(size, 0); ihdr.writeUInt32BE(size, 4); ihdr[8] = 8; ihdr[9] = 2
  const row = Buffer.concat([Buffer.from([0]), Buffer.alloc(size * 3, 120)])
  const raw = Buffer.concat(Array.from({ length: size }, () => row))
  return new File([Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))])], 'portrait.png', { type: 'image/png' })
}
const asCustomer = (path, init = {}) => fetch(`${API}${path}`, { ...init, headers: { Authorization: `Bearer ${state.customer}`, 'Content-Type': 'application/json', ...init.headers } })

test('setup: the admin signs in, customers get tokens', async () => {
  const controller = createAuthController({ auth: supabase, api, store: createSessionStore(createMemoryStorage()) })
  await controller.login('admin@e2e.test', E.E2E_PASSWORD)
  state.customer = (await supabase.signInWithPassword('customer@e2e.test', E.E2E_PASSWORD)).accessToken
})

test('every new route refuses a customer with 403 admin_required', async () => {
  const id = '00000000-0000-0000-0000-000000000000'
  const routes = [['GET', '/admin/hairstyles/summary'], ['GET', '/admin/hairstyles'], ['GET', `/admin/hairstyles/${id}`], ['POST', `/admin/hairstyles/${id}/publish`], ['DELETE', `/admin/hairstyles/${id}?confirm_name=x`],
    ['GET', '/admin/beard-styles/summary'], ['GET', '/admin/beard-styles'], ['PATCH', `/admin/beard-styles/${id}`], ['GET', '/admin/revenue/monetization'], ['GET', '/admin/revenue/overview'], ['GET', '/admin/revenue/transactions']]
  for (const [method, path] of routes) {
    const res = await asCustomer(path, { method, body: ['GET', 'DELETE'].includes(method) ? undefined : '{}' })
    assert.equal(res.status, 403, `${method} ${path}`)
    assert.equal((await res.json()).error.code, 'admin_required')
  }
})

test('hairstyle: upload as a draft, counts move by exactly one, preview photo, edit, publish, unpublish', async () => {
  state.hairBefore = await hairstylesService.summary()
  const created = await hairstylesService.upload(glb(cap(40), 'classic_short.glb'), {})
  state.hair = created
  assert.equal(created.kind, 'hair')
  assert.equal(created.name, 'Classic Short')
  assert.equal(created.is_active, false)
  assert.equal(created.has_human_photo, false)
  assert.equal(publishCheck(created).ok, true)
  assert.match(publishCheck(created).warnings[0], /realistic preview photo/)

  const photo = await hairstylesService.setPhoto(created, png())
  assert.equal(photo.thumbnail_path !== created.thumbnail_path, true)
  const refreshed = await hairstylesService.get(created.id)
  assert.equal(refreshed.has_human_photo, true)
  assert.deepEqual(publishCheck(refreshed).warnings, [])

  const after = await hairstylesService.summary()
  assert.equal(after.total, state.hairBefore.total + 1)
  assert.equal(after.draft, state.hairBefore.draft + 1)
  assert.equal(after.published, state.hairBefore.published)

  const edited = await hairstylesService.update(created.id, { name: 'Classic Short Cut', description: 'Neat', sort_order: 2 })
  assert.deepEqual([edited.name, edited.description, edited.sort_order], ['Classic Short Cut', 'Neat', 2])

  const live = await hairstylesService.publish(created.id)
  assert.equal(live.is_active && live.live, true)
  assert.equal((await hairstylesService.summary()).published, state.hairBefore.published + 1)
  const customerList = await (await asCustomer('/filters')).json()
  assert.ok(customerList.items.some((f) => f.id === created.id), 'a published hairstyle reaches customers')
  assert.equal((await hairstylesService.unpublish(created.id)).is_active, false)
  const customerAfter = await (await asCustomer('/filters')).json()
  assert.ok(!customerAfter.items.some((f) => f.id === created.id), 'an unpublished one does not')
})

test('hairstyle: the same name or the same file is refused and nothing is created', async () => {
  const total = (await hairstylesService.summary()).total
  const sameName = await rejection(hairstylesService.upload(glb(cap(36), 'other.glb'), { name: 'classic short cut' }))
  assert.equal(sameName.status, 409)
  assert.equal(sameName.code, 'duplicate_style')
  const sameFile = await rejection(hairstylesService.upload(glb(cap(40), 'renamed.glb'), { name: 'A Brand New Name' }))
  assert.equal(sameFile.status, 409)
  assert.equal(sameFile.code, 'duplicate_model')
  assert.equal((await hairstylesService.summary()).total, total)
  const wrongShape = await rejection(hairstylesService.upload(glb(chin(40), 'beard_in_hair.glb'), {}))
  assert.equal(wrongShape.code, 'kind_mismatch')
  assert.equal((await hairstylesService.summary()).total, total)
})

test('beards and moustaches are counted separately and filtered by category', async () => {
  const before = await beardStylesService.summary()
  const beard = await beardStylesService.upload(glb(chin(40), 'full_beard.glb'), { style: 'beard' })
  const mous = await beardStylesService.upload(glb(chin(36), 'handlebar.glb'), { style: 'moustache' })
  state.beard = beard
  state.moustache = mous
  assert.deepEqual([beard.style, mous.style], ['beard', 'moustache'])
  const after = await beardStylesService.summary()
  const by = (s, style) => s.by_style.find((x) => x.style === style)
  assert.equal(after.total, before.total + 2)
  assert.equal(by(after, 'beard').total, by(before, 'beard').total + 1)
  assert.equal(by(after, 'moustache').total, by(before, 'moustache').total + 1)
  assert.equal(by(after, 'beard').total + by(after, 'moustache').total, after.total)
  const moustaches = await beardStylesService.list({ style: 'moustache', page_size: 100 })
  assert.ok(moustaches.items.some((i) => i.id === mous.id) && !moustaches.items.some((i) => i.id === beard.id))
  assert.ok((await beardStylesService.list({ q: 'handle', page_size: 100 })).items.some((i) => i.id === mous.id))
  const relabelled = await beardStylesService.update(mous.id, { style: 'beard' })
  assert.equal(relabelled.style, 'beard')
  assert.equal((await beardStylesService.summary()).by_style.find((x) => x.style === 'moustache').total, by(before, 'moustache').total)
})

test('an item is only reachable through its own section', async () => {
  assert.equal((await rejection(beardStylesService.get(state.hair.id))).status, 404)
  assert.equal((await rejection(hairstylesService.get(state.beard.id))).status, 404)
  assert.equal((await rejection(hairstylesService.publish(state.beard.id))).status, 404)
})

test('filters that already exist without a type are counted, listed, and can be sorted into a section', async () => {
  const before = await hairstylesService.summary()
  const category = await categoriesService.create({ name: 'Handmade E2E', description: null, sort_order: 90 })
  const untyped = await filtersService.create({ category_id: category.id, name: 'Old Hand-made Crop', sort_order: 0 })
  const after = await hairstylesService.summary()
  assert.equal(after.app_filters.total, before.app_filters.total + 1)
  assert.equal(after.app_filters.unclassified, before.app_filters.unclassified + 1)
  assert.equal(after.total, before.total, 'not counted as a hairstyle until it is sorted')

  const listed = await hairstylesService.listUnclassified({ page: 1, page_size: 50 })
  assert.ok(listed.items.some((i) => i.id === untyped.id && i.kind === null))

  const sorted = await beardStylesService.classify(untyped.id, 'moustache')
  assert.equal(sorted.kind, 'beard')
  assert.equal(sorted.style, 'moustache')
  assert.equal((await rejection(hairstylesService.classify(untyped.id))).code, 'already_classified')
  const end = await hairstylesService.summary()
  assert.equal(end.app_filters.total, after.app_filters.total, 'the whole catalogue is unchanged')
  assert.equal(end.app_filters.beard, after.app_filters.beard + 1)
  assert.equal(end.app_filters.unclassified, before.app_filters.unclassified)

  await beardStylesService.remove(sorted)
  await categoriesService.remove(category.id)
})

test('the looks built into the Flutter app are reported, and are admin-only', async () => {
  const built = await bundledFiltersService.get()
  assert.ok(built.total > 0)
  assert.equal(built.total, built.items.length)
  assert.equal(built.hair + built.beard, built.total)
  assert.match(built.app_version, /^\d+\.\d+\.\d+/)
  const res = await asCustomer('/admin/bundled-filters')
  assert.equal(res.status, 403)
})

test('delete needs the exact name, removes the record and its files, and the name is free again', async () => {
  const wrong = await rejection(hairstylesService.remove({ id: state.hair.id, name: 'Not the name' }))
  assert.equal(wrong.code, 'confirmation_mismatch')
  assert.ok(await hairstylesService.get(state.hair.id))
  const files = (await (await fetch(`${E.E2E_STORAGE_URL}/_objects`)).json()).length
  await hairstylesService.remove({ id: state.hair.id, name: 'Classic Short Cut' })
  assert.equal((await rejection(hairstylesService.get(state.hair.id))).status, 404)
  assert.equal((await hairstylesService.summary()).total, state.hairBefore.total)
  assert.ok((await (await fetch(`${E.E2E_STORAGE_URL}/_objects`)).json()).length < files, 'stored files were removed')
  const again = await hairstylesService.upload(glb(cap(40), 'classic_short.glb'), {})
  assert.equal(again.name, 'Classic Short')
  await hairstylesService.remove(again)
  for (const item of [state.beard, state.moustache]) await beardStylesService.remove(item)
})

test('revenue: derived only from store-verified purchases; a manual grant changes nothing', async () => {
  const range = rangeParams(defaultRange())
  const m = await revenueService.monetization()
  assert.equal(m.amount_basis, 'plan_reference_price')
  assert.equal(m.amounts_are_estimates, true)
  assert.equal(m.google_play_verification, false)
  assert.ok(m.store_transactions >= 1, 'the seeded store purchase is recorded')
  assert.ok(m.missing_integrations.some((i) => i.code === 'store_verification'))
  assert.ok(m.missing_integrations.some((i) => i.code === 'payment_ledger'))

  const before = await revenueService.overview(range)
  const inr = before.all_time.find((t) => t.currency === 'INR')
  assert.ok(inr && inr.transactions >= 1 && inr.amount >= 99)
  const listed = await revenueService.transactions({ ...range, page: 1, page_size: 100 })
  const inRange = before.selected_range.reduce((n, t) => n + t.transactions, 0)
  assert.equal(listed.total, inRange, 'the history lists exactly the purchases the totals count')
  assert.ok(listed.items.every((t) => t.amount_basis === 'plan_reference_price' && t.store_transaction_id && ['android', 'ios'].includes(t.platform)))
  assert.ok(listed.items.some((t) => t.store_transaction_id === 'GPA.e2e-1' && t.amount === 99 && t.currency === 'INR'))

  const users = await (await asCustomer('/users/me')).json()
  await subscriptionsService.grantManual({ user_id: users.id, plan_id: E.E2E_STORE_PLAN_ID })
  const after = await revenueService.overview(range)
  assert.deepEqual(after.all_time, before.all_time, 'a manual grant is not revenue')
  assert.equal(after.monetization.manual_grants, before.monetization.manual_grants + 1)
  assert.equal((await revenueService.transactions({ ...range, page: 1, page_size: 100 })).total, listed.total)

  assert.equal((await revenueService.transactions({ ...range, platform: 'ios' })).total, 0)
  assert.equal((await revenueService.transactions({ ...range, platform: 'android', q: 'e2e-1' })).total, 1)
  const e = await rejection(revenueService.overview({ date_from: '2026-12-31', date_to: '2026-01-01' }))
  assert.equal(e.status, 422)

  const csv = transactionsToCsv(listed.items)
  assert.equal(csv.trim().split('\r\n').length, listed.items.length + 1)
  assert.ok(csv.includes('GPA.e2e-1'))
  assert.equal(csvCell('=1+1').startsWith("'"), true)
})
