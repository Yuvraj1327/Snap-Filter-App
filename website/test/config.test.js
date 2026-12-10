import assert from 'node:assert/strict'
import { test } from 'node:test'

import { loadSiteConfig } from '../src/config/site.js'

const PLAY = 'https://play.google.com/store/apps/details?id=com.acme.snap'
const STORE = 'https://apps.apple.com/in/app/snap/id123456789'

test('nothing configured: defaults only, nothing invented', () => {
  const c = loadSiteConfig({})
  assert.equal(c.appName, 'Snap Filter App')
  assert.equal(c.siteUrlIsPlaceholder, true)
  assert.deepEqual(c.stores, { googlePlay: '', appStore: '' })
  assert.equal(c.contact.supportEmail, '')
  assert.equal(c.company.name, '')
  assert.deepEqual(c.issues, [])
})

test('valid store links are kept; both are independently configurable', () => {
  assert.equal(loadSiteConfig({ PUBLIC_GOOGLE_PLAY_URL: PLAY }).stores.googlePlay, PLAY)
  assert.equal(loadSiteConfig({ PUBLIC_GOOGLE_PLAY_URL: PLAY }).stores.appStore, '')
  assert.equal(loadSiteConfig({ PUBLIC_APP_STORE_URL: STORE }).stores.appStore, STORE)
})

test('fake, placeholder or wrong-host store links are rejected with a reported reason', () => {
  const bad = {
    PUBLIC_GOOGLE_PLAY_URL: 'https://example.com/app',
    PUBLIC_APP_STORE_URL: 'https://play.google.com/store/apps/details?id=x', // right shape, wrong store
  }
  const c = loadSiteConfig(bad)
  assert.equal(c.stores.googlePlay, '')
  assert.equal(c.stores.appStore, '')
  assert.equal(c.issues.length, 2)
  for (const v of ['http://play.google.com/x', 'not a url', '#', 'javascript:alert(1)', 'https://play.google.com.evil.test/x']) {
    assert.equal(loadSiteConfig({ PUBLIC_GOOGLE_PLAY_URL: v }).stores.googlePlay, '', v)
  }
})

test('emails and phone numbers are validated, never guessed', () => {
  const c = loadSiteConfig({ PUBLIC_SUPPORT_EMAIL: 'help@acme.test', PUBLIC_CONTACT_EMAIL: 'support@example.com', PUBLIC_CONTACT_PHONE: '+91 98765-43210' })
  assert.equal(c.contact.supportEmail, 'help@acme.test')
  assert.equal(c.contact.contactEmail, '') // placeholder domain
  assert.equal(c.contact.phone, '+91 98765-43210')
  assert.equal(c.contact.phoneHref, '+919876543210')
  assert.equal(loadSiteConfig({ PUBLIC_SUPPORT_EMAIL: 'not-an-email' }).contact.supportEmail, '')
  assert.equal(loadSiteConfig({ PUBLIC_CONTACT_PHONE: 'abc' }).contact.phone, '')
})

test('site URL: normalised when valid, placeholder (noindex) when missing or invalid', () => {
  const ok = loadSiteConfig({ PUBLIC_SITE_URL: 'https://snap.test/' })
  assert.equal(ok.siteUrl, 'https://snap.test')
  assert.equal(ok.siteUrlIsPlaceholder, false)
  assert.equal(loadSiteConfig({ PUBLIC_SITE_URL: 'nope' }).siteUrlIsPlaceholder, true)
})

test('legal URLs and optional links', () => {
  const c = loadSiteConfig({ PUBLIC_TERMS_URL: 'https://legal.acme.test/terms', PUBLIC_PRIVACY_URL: 'http://insecure.test/p', PUBLIC_OG_IMAGE_URL: 'https://snap.test/og.png' })
  assert.equal(c.legal.termsUrl, 'https://legal.acme.test/terms')
  assert.equal(c.legal.privacyUrl, '') // http is refused
  assert.equal(c.ogImageUrl, 'https://snap.test/og.png')
})
