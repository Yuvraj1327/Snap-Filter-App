import assert from 'node:assert/strict'
import { test } from 'node:test'

import { createSupabaseAuth } from './supabaseAuth.js'

function make(responder) {
  const calls = []
  const fetchImpl = async (url, init) => {
    calls.push({ url, init })
    const r = responder(url, init)
    return { ok: r.status < 300, status: r.status, json: async () => r.body }
  }
  return { auth: createSupabaseAuth({ url: 'https://p.supabase.co', anonKey: 'ANON', fetchImpl }), calls }
}

test('updateUser PUTs to /user with the caller token (not the anon key)', async () => {
  const { auth, calls } = make(() => ({ status: 200, body: { id: 'u' } }))
  await auth.updateUser('USER-TOKEN', { password: 'new-secret-1' })
  assert.equal(calls[0].url, 'https://p.supabase.co/auth/v1/user')
  assert.equal(calls[0].init.method, 'PUT')
  assert.equal(calls[0].init.headers.Authorization, 'Bearer USER-TOKEN')
  assert.equal(calls[0].init.headers.apikey, 'ANON')
  assert.deepEqual(JSON.parse(calls[0].init.body), { password: 'new-secret-1' })
})

test('user-update errors map to helpful messages and never echo server text', async () => {
  const cases = {
    same_password: /different from the current/,
    weak_password: /too weak/,
    email_exists: /already in use/,
    email_address_invalid: /valid email/,
  }
  for (const [code, pattern] of Object.entries(cases)) {
    const { auth } = make(() => ({ status: 422, body: { error_code: code, msg: 'internal detail xyz' } }))
    await assert.rejects(auth.updateUser('t', { password: 'x' }), (e) => pattern.test(e.message) && !e.message.includes('xyz'), code)
  }
  const { auth } = make(() => ({ status: 500, body: { msg: 'stack trace' } }))
  await assert.rejects(auth.updateUser('t', {}), (e) => /could not be saved/.test(e.message) && !/stack/.test(e.message))
})

test('recover posts the email with a redirect back to the panel', async () => {
  const { auth, calls } = make(() => ({ status: 200, body: {} }))
  await auth.recover('ada@x.test', 'https://admin.test/reset-password')
  assert.equal(calls[0].url, 'https://p.supabase.co/auth/v1/recover?redirect_to=https%3A%2F%2Fadmin.test%2Freset-password')
  assert.equal(calls[0].init.method, 'POST')
  assert.deepEqual(JSON.parse(calls[0].init.body), { email: 'ada@x.test' })
  assert.equal(calls[0].init.headers.Authorization, 'Bearer ANON')
})

test('recover failures use a reset-specific message, rate limits are explained', async () => {
  const { auth } = make(() => ({ status: 500, body: {} }))
  await assert.rejects(auth.recover('a@x.test'), /reset email could not be sent/)
  const limited = make(() => ({ status: 429, body: { error_code: 'over_email_send_rate_limit' } }))
  await assert.rejects(limited.auth.recover('a@x.test'), /Too many attempts/)
})

test('signOut scopes: default stays global (existing behaviour), local is explicit, errors are swallowed', async () => {
  const { auth, calls } = make(() => ({ status: 204, body: null }))
  await auth.signOut('tok')
  await auth.signOut('tok', { scope: 'local' })
  assert.equal(calls[0].url, 'https://p.supabase.co/auth/v1/logout')
  assert.equal(calls[1].url, 'https://p.supabase.co/auth/v1/logout?scope=local')
  const failing = make(() => ({ status: 500, body: {} }))
  await assert.doesNotReject(failing.auth.signOut('tok', { scope: 'local' }))
})

test('signing out other sessions uses scope=others and, unlike signOut, reports failure', async () => {
  const ok = make(() => ({ status: 204, body: null }))
  await ok.auth.signOutOtherSessions('tok')
  assert.equal(ok.calls[0].url, 'https://p.supabase.co/auth/v1/logout?scope=others')
  assert.equal(ok.calls[0].init.headers.Authorization, 'Bearer tok')
  const bad = make(() => ({ status: 500, body: {} }))
  await assert.rejects(bad.auth.signOutOtherSessions('tok'), /Other sessions could not be signed out/)
})
