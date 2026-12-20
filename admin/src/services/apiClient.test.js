import assert from 'node:assert/strict'
import { test } from 'node:test'

import { buildQuery, createApiClient } from './apiClient.js'

function fakeFetch(responses, calls = []) {
  return async (url, init) => {
    calls.push({ url, init })
    const next = responses.shift()
    if (next instanceof Error) throw next
    return {
      ok: next.status >= 200 && next.status < 300,
      status: next.status,
      json: async () => {
        if (next.body === undefined) throw new Error('no body')
        return next.body
      },
    }
  }
}

const envelope = (code, message) => ({ error: { code, message, details: null } })

test('buildQuery skips empty values and encodes the rest', () => {
  assert.equal(buildQuery({ q: 'a b', page: 2, is_active: false, x: undefined, y: null, z: '' }), '?q=a+b&page=2&is_active=false')
  assert.equal(buildQuery({}), '')
})

test('attaches the Bearer token, JSON body and query string', async () => {
  const calls = []
  const client = createApiClient({ baseUrl: 'http://x/api/v1', fetchImpl: fakeFetch([{ status: 200, body: { ok: 1 } }], calls) })
  client.configure({ getAccessToken: async () => 'tok' })
  const out = await client.post('/admin/things', { a: 1 }, { query: { page: 1 } })
  assert.deepEqual(out, { ok: 1 })
  assert.equal(calls[0].url, 'http://x/api/v1/admin/things?page=1')
  assert.equal(calls[0].init.headers.Authorization, 'Bearer tok')
  assert.equal(calls[0].init.headers['Content-Type'], 'application/json')
  assert.equal(calls[0].init.body, '{"a":1}')
})

test('204 resolves to null', async () => {
  const client = createApiClient({ baseUrl: 'http://x', fetchImpl: fakeFetch([{ status: 204 }]) })
  assert.equal(await client.delete('/a'), null)
})

test('maps the backend error envelope to ApiError', async () => {
  const client = createApiClient({ baseUrl: 'http://x', fetchImpl: fakeFetch([{ status: 409, body: envelope('category_not_empty', 'Move first') }]) })
  await assert.rejects(client.delete('/a'), (e) => e.code === 'category_not_empty' && e.status === 409 && e.message === 'Move first')
})

test('network failures become network_error', async () => {
  const client = createApiClient({ baseUrl: 'http://x', fetchImpl: fakeFetch([new TypeError('down')]) })
  await assert.rejects(client.get('/a'), (e) => e.code === 'network_error')
})

test('401 refreshes once, retries with the new token and succeeds', async () => {
  const calls = []
  let token = 'old'
  const client = createApiClient({
    baseUrl: 'http://x',
    fetchImpl: fakeFetch([{ status: 401, body: envelope('unauthorized', 'expired') }, { status: 200, body: { ok: true } }], calls),
  })
  let unauthorized = 0
  client.configure({
    getAccessToken: async () => token,
    refreshSession: async () => ((token = 'new'), true),
    onUnauthorized: () => unauthorized++,
  })
  assert.deepEqual(await client.get('/a'), { ok: true })
  assert.equal(calls[1].init.headers.Authorization, 'Bearer new')
  assert.equal(unauthorized, 0)
})

test('a second 401 (or failed refresh) reports the session as over', async () => {
  const client = createApiClient({
    baseUrl: 'http://x',
    fetchImpl: fakeFetch([{ status: 401, body: envelope('unauthorized', 'x') }, { status: 401, body: envelope('unauthorized', 'x') }]),
  })
  let unauthorized = 0
  client.configure({ getAccessToken: async () => 't', refreshSession: async () => true, onUnauthorized: () => unauthorized++ })
  await assert.rejects(client.get('/a'), (e) => e.status === 401)
  assert.equal(unauthorized, 1)

  const failing = createApiClient({ baseUrl: 'http://x', fetchImpl: fakeFetch([{ status: 401, body: envelope('unauthorized', 'x') }]) })
  failing.configure({ getAccessToken: async () => 't', refreshSession: async () => false, onUnauthorized: () => unauthorized++ })
  await assert.rejects(failing.get('/a'))
  assert.equal(unauthorized, 2)
})

test('403 is reported to onForbidden and thrown', async () => {
  const client = createApiClient({ baseUrl: 'http://x', fetchImpl: fakeFetch([{ status: 403, body: envelope('admin_required', 'no') }]) })
  const seen = []
  client.configure({ getAccessToken: async () => 't', onForbidden: (e) => seen.push(e.code) })
  await assert.rejects(client.get('/a'), (e) => e.isForbidden)
  assert.deepEqual(seen, ['admin_required'])
})

test('requests without a token never trigger a refresh', async () => {
  const client = createApiClient({ baseUrl: 'http://x', fetchImpl: fakeFetch([{ status: 401, body: envelope('unauthorized', 'x') }]) })
  let refreshed = 0
  client.configure({ refreshSession: async () => (refreshed++, true) })
  await assert.rejects(client.get('/a'))
  assert.equal(refreshed, 0)
})

test('a File/Blob body is sent as it is, with its own content type (not JSON-encoded)', async () => {
  const calls = []
  const api = createApiClient({ baseUrl: 'http://x/api/v1', fetchImpl: fakeFetch([{ status: 201, body: { id: '1' } }], calls) })
  api.configure({ getAccessToken: async () => 'tok' })
  const picture = new Blob(['PNGDATA'], { type: 'image/png' })
  await api.post('/admin/filters/auto', picture, { query: { filename: 'a b.png', name: undefined } })
  assert.equal(calls[0].url, 'http://x/api/v1/admin/filters/auto?filename=a+b.png')
  assert.equal(calls[0].init.body, picture)
  assert.equal(calls[0].init.headers['Content-Type'], 'image/png')
  assert.equal(calls[0].init.headers.Authorization, 'Bearer tok')
})
