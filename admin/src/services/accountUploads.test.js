import assert from 'node:assert/strict'
import { afterEach, beforeEach, test } from 'node:test'

import { accountService } from './accountService.js'
import { api } from './apiClient.js'
import { appConfigService } from './appConfigService.js'

// Records every request the services make and answers from a script.
let calls
const realFetch = globalThis.fetch

beforeEach(() => {
  calls = []
  api.configure({ baseUrl: 'http://api.test/v1', getAccessToken: async () => 'admin-token' })
  globalThis.fetch = async (url, init) => {
    calls.push({ url: String(url), method: init.method, headers: init.headers, body: init.body })
    if (String(url).includes('/avatar-upload') || String(url).includes('/logo-upload')) {
      return { ok: true, status: 200, json: async () => ({ path: 'u1/avatar-x-me.png', upload_url: 'http://storage.test/up?token=t', token: 't' }) }
    }
    if (String(url).startsWith('http://storage.test')) return { ok: true, status: 200, json: async () => ({}) }
    return { ok: true, status: 200, json: async () => ({ saved: true }) }
  }
})
afterEach(() => {
  globalThis.fetch = realFetch
})

const png = new File([new Uint8Array([1, 2, 3])], 'me.png', { type: 'image/png' })

test('avatar upload: signed URL, then the file straight to storage, then the profile points at it', async () => {
  await accountService.uploadAvatar(png)
  assert.deepEqual(calls.map((c) => [c.method, c.url]), [
    ['POST', 'http://api.test/v1/admin/me/avatar-upload'],
    ['PUT', 'http://storage.test/up?token=t'],
    ['PATCH', 'http://api.test/v1/admin/me/profile'],
  ])
  assert.deepEqual(JSON.parse(calls[0].body), { filename: 'me.png' })
  assert.ok(calls[1].body instanceof FormData && calls[1].body.get('file').name === 'me.png')
  assert.equal(calls[1].headers.Authorization, undefined, 'the admin token is never sent to storage')
  assert.deepEqual(JSON.parse(calls[2].body), { avatar_path: 'u1/avatar-x-me.png' })
  assert.equal(calls[0].headers.Authorization, 'Bearer admin-token')
})

test('logo upload follows the same flow against app-settings', async () => {
  await appConfigService.uploadLogo(png)
  assert.deepEqual(calls.map((c) => [c.method, c.url]), [
    ['POST', 'http://api.test/v1/admin/app-settings/logo-upload'],
    ['PUT', 'http://storage.test/up?token=t'],
    ['PATCH', 'http://api.test/v1/admin/app-settings'],
  ])
})

test('a failed upload never saves a path to a file that is not there', async () => {
  const real = globalThis.fetch
  globalThis.fetch = async (url, init) => (String(url).startsWith('http://storage.test') ? { ok: false, status: 500, json: async () => ({}) } : real(url, init))
  await assert.rejects(accountService.uploadAvatar(png), (e) => e.code === 'upload_failed')
  assert.ok(!calls.some((c) => c.method === 'PATCH'))
})

test('removing a picture or logo clears the path; language codes are URL-encoded', async () => {
  await accountService.removeAvatar()
  await appConfigService.removeLogo()
  await appConfigService.updateLanguage('pt-BR', { is_active: false })
  await appConfigService.removeLanguage('a/b')
  assert.deepEqual(JSON.parse(calls[0].body), { avatar_path: null })
  assert.deepEqual(JSON.parse(calls[1].body), { logo_path: null })
  assert.equal(calls[2].url, 'http://api.test/v1/admin/languages/pt-BR')
  assert.equal(calls[3].url, 'http://api.test/v1/admin/languages/a%2Fb')
})
