import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'

import { api } from './apiClient.js'
import { filtersService } from './filtersService.js'

const realFetch = globalThis.fetch
let calls

beforeEach(() => {
  calls = []
  api.configure({ baseUrl: 'http://t/api/v1', getAccessToken: async () => 'tok' })
  globalThis.fetch = async (url, init) => {
    calls.push({ url, init })
    return { ok: true, status: 200, json: async () => ({ id: 'f1', name: 'Auto', kind: 'hair' }) }
  }
})
afterEach(() => {
  globalThis.fetch = realFetch
})

test('autoUpload sends only the picture and its file name: no technical fields exist', async () => {
  const file = new File(['x'], 'classic_short.png', { type: 'image/png' })
  await filtersService.autoUpload(file)
  assert.equal(calls.length, 1)
  assert.equal(calls[0].url, 'http://t/api/v1/admin/filters/auto?filename=classic_short.png')
  assert.equal(calls[0].init.method, 'POST')
  assert.equal(calls[0].init.body, file)
})

test('publish enables the filter; it first saves the name or corrected type only if they changed', async () => {
  const filter = { id: 'f1', name: 'Auto', kind: 'hair' }
  await filtersService.publish(filter, { name: 'Auto', kind: 'hair' })
  assert.deepEqual(calls.map((c) => [c.init.method, c.url.split('/api/v1')[1]]), [['POST', '/admin/filters/f1/enable']])

  calls.length = 0
  await filtersService.publish(filter, { name: 'Fancy Cut', kind: 'beard' })
  assert.deepEqual(calls.map((c) => [c.init.method, c.url.split('/api/v1')[1]]), [
    ['PATCH', '/admin/filters/f1'],
    ['POST', '/admin/filters/f1/enable'],
  ])
  assert.deepEqual(JSON.parse(calls[0].init.body), { kind: 'beard', name: 'Fancy Cut' })
})

test('publish of an uncertain type always sends the type: that is the confirmation the backend requires', async () => {
  const filter = { id: 'f1', name: 'Auto', kind: 'beard', asset_meta: { needs_review: true } }
  await filtersService.publish(filter, { name: 'Auto', kind: 'beard' }) // unchanged type, but confirmed
  assert.deepEqual(calls.map((c) => [c.init.method, c.url.split('/api/v1')[1]]), [
    ['PATCH', '/admin/filters/f1'],
    ['POST', '/admin/filters/f1/enable'],
  ])
  assert.deepEqual(JSON.parse(calls[0].init.body), { kind: 'beard' })
})

test('setPreviewImage sends the portrait as the raw body to the dedicated endpoint: nothing about the model or the alignment', async () => {
  const file = new File(['x'], 'classic_short.png', { type: 'image/png' })
  await filtersService.setPreviewImage({ id: 'f1' }, file)
  assert.equal(calls.length, 1)
  assert.equal(calls[0].url, 'http://t/api/v1/admin/filters/f1/preview-image')
  assert.equal(calls[0].init.method, 'PUT')
  assert.equal(calls[0].init.body.type, 'image/png')
  assert.equal(calls[0].init.body.size, 1)
})
