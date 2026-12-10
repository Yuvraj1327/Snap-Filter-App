import assert from 'node:assert/strict'
import { test } from 'node:test'

import { createSupabaseAuth } from './supabaseAuth.js'
import { createMemoryStorage, createSessionStore } from './sessionStore.js'

function make(responder) {
  const calls = []
  const fetchImpl = async (url, init) => {
    calls.push({ url, init })
    const r = responder(url, init)
    return { ok: r.status < 300, status: r.status, json: async () => r.body }
  }
  return { auth: createSupabaseAuth({ url: 'https://p.supabase.co', anonKey: 'ANON', fetchImpl, now: () => 1000 }), calls }
}

test('password sign-in calls GoTrue with the anon key only and maps the session', async () => {
  const { auth, calls } = make(() => ({
    status: 200,
    body: { access_token: 'a', refresh_token: 'r', expires_in: 60, user: { id: 'u', email: 'e@x.test' } },
  }))
  const session = await auth.signInWithPassword('e@x.test', 'pw')
  assert.deepEqual(session, { accessToken: 'a', refreshToken: 'r', expiresAt: 61_000, email: 'e@x.test', userId: 'u' })
  assert.equal(calls[0].url, 'https://p.supabase.co/auth/v1/token?grant_type=password')
  assert.equal(calls[0].init.headers.apikey, 'ANON')
  assert.equal(calls[0].init.headers.Authorization, 'Bearer ANON')
})

test('invalid credentials give a friendly message and never echo server text', async () => {
  const { auth } = make(() => ({ status: 400, body: { error_code: 'invalid_credentials', msg: 'Invalid login credentials' } }))
  await assert.rejects(auth.signInWithPassword('e', 'p'), (e) => e.code === 'invalid_credentials' && e.message === 'Incorrect email or password.')
})

test('unknown auth failures use a generic message', async () => {
  const { auth } = make(() => ({ status: 500, body: { msg: 'internal stack trace' } }))
  await assert.rejects(auth.signInWithPassword('e', 'p'), (e) => !e.message.includes('stack'))
})

test('refresh uses the refresh_token grant; signOut swallows failures', async () => {
  const { auth, calls } = make((url) => (url.includes('logout') ? { status: 500, body: null } : { status: 200, body: { access_token: 'a2', refresh_token: 'r2', expires_in: 1 } }))
  assert.equal((await auth.refresh('r1')).accessToken, 'a2')
  assert.equal(calls[0].url.endsWith('grant_type=refresh_token'), true)
  assert.equal(JSON.parse(calls[0].init.body).refresh_token, 'r1')
  await auth.signOut('a2')
})

test('session store round-trips and rejects corrupt data', () => {
  const storage = createMemoryStorage()
  const store = createSessionStore(storage)
  assert.equal(store.load(), null)
  const s = { accessToken: 'a', refreshToken: 'r', expiresAt: 5 }
  store.save(s)
  assert.deepEqual(store.load(), s)
  storage.setItem('snapfilter.admin.session', '{bad json')
  assert.equal(store.load(), null)
  storage.setItem('snapfilter.admin.session', JSON.stringify({ accessToken: 1 }))
  assert.equal(store.load(), null)
  store.save(s)
  store.clear()
  assert.equal(store.load(), null)
})
