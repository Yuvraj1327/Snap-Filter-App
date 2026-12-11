import assert from 'node:assert/strict'
import { test } from 'node:test'

import {
  isEmail, validateAppSettings, validateDisplayName, validateEmailChange, validateFeedbackNote, validateImageFile,
  validateLanguage, validateNewPassword, validatePasswordChange,
} from './validation.js'

const ok = { app_name: 'Snap Filter' }

test('app settings: a valid minimal record passes, blanks are fine for optional fields', () => {
  assert.deepEqual(validateAppSettings(ok), {})
  assert.deepEqual(validateAppSettings({ ...ok, support_email: '', website_url: '  ', latest_version_ios: '' }), {})
})

test('app settings: name, email, URLs and versions are checked', () => {
  const e = validateAppSettings({
    app_name: '  ', support_email: 'nope', website_url: 'ftp://x.test', facebook_url: 'javascript:alert(1)',
    terms_url: 'https://ok.test/terms', latest_version_android: '1.2', min_supported_version_ios: 'v1.0.0',
  })
  assert.match(e.app_name, /required/)
  assert.match(e.support_email, /valid email/)
  assert.match(e.website_url, /http/)
  assert.match(e.facebook_url, /http/)
  assert.equal(e.terms_url, undefined)
  assert.match(e.latest_version_android, /1\.4\.0/)
  assert.match(e.min_supported_version_ios, /1\.4\.0/)
  assert.match(validateAppSettings({ app_name: 'x'.repeat(101) }).app_name, /at most 100/)
  assert.match(validateAppSettings({ ...ok, website_url: `https://x.test/${'a'.repeat(500)}` }).website_url, /at most 500/)
})

test('app settings: minimum version may not exceed the latest, compared numerically', () => {
  assert.match(validateAppSettings({ ...ok, min_supported_version_android: '2.0.0', latest_version_android: '1.9.9' }).min_supported_version_android, /cannot be above/)
  assert.deepEqual(validateAppSettings({ ...ok, min_supported_version_android: '1.10.0', latest_version_android: '1.9.0' }).min_supported_version_android === undefined, false) // 1.10 > 1.9
  assert.deepEqual(validateAppSettings({ ...ok, min_supported_version_android: '1.9.0', latest_version_android: '1.10.0' }), {})
  assert.deepEqual(validateAppSettings({ ...ok, min_supported_version_ios: '1.0.0', latest_version_ios: '1.0.0' }), {})
})

test('app settings: forcing an update needs a latest version', () => {
  assert.match(validateAppSettings({ ...ok, force_update: true }).force_update, /latest version/)
  assert.deepEqual(validateAppSettings({ ...ok, force_update: true, latest_version_ios: '1.0.0' }), {})
})

test('languages', () => {
  assert.deepEqual(validateLanguage({ code: 'pt-BR', name: 'Portuguese', sort_order: '2' }), {})
  assert.match(validateLanguage({ code: 'EN', name: 'x' }).code, /language code/)
  assert.match(validateLanguage({ code: 'english', name: 'x' }).code, /language code/)
  assert.match(validateLanguage({ code: 'en', name: '' }).name, /required/)
  assert.match(validateLanguage({ code: 'en', name: 'x', sort_order: '-1' }).sort_order, /between/)
  assert.deepEqual(validateLanguage({ code: 'ignored', name: 'x' }, { isNew: false }), {}) // code is fixed once created
})

test('password change: requires the current password, 8+ chars, a different value, and a matching confirmation', () => {
  assert.deepEqual(validatePasswordChange({ currentPassword: 'old-pass-1', newPassword: 'new-pass-22', confirmPassword: 'new-pass-22' }), {})
  const e = validatePasswordChange({ currentPassword: '', newPassword: 'short', confirmPassword: 'other' })
  assert.match(e.currentPassword, /required/)
  assert.match(e.newPassword, /at least 8/)
  assert.match(e.confirmPassword, /do not match/)
  assert.match(validatePasswordChange({ currentPassword: 'same-pass-1', newPassword: 'same-pass-1', confirmPassword: 'same-pass-1' }).newPassword, /different/)
  assert.match(validatePasswordChange({}).newPassword, /required/)
  assert.deepEqual(validateNewPassword({ newPassword: 'long-enough', confirmPassword: 'long-enough' }), {})
  assert.match(validateNewPassword({ newPassword: 'abc', confirmPassword: 'abc' }).newPassword, /at least 8/)
})

test('email change', () => {
  assert.deepEqual(validateEmailChange({ newEmail: 'new@x.test', currentPassword: 'p' }, 'old@x.test'), {})
  assert.match(validateEmailChange({ newEmail: '', currentPassword: 'p' }, 'a@x.test').newEmail, /Enter the new/)
  assert.match(validateEmailChange({ newEmail: 'bad', currentPassword: 'p' }, 'a@x.test').newEmail, /valid email/)
  assert.match(validateEmailChange({ newEmail: 'A@X.test', currentPassword: 'p' }, 'a@x.test').newEmail, /already your email/)
  assert.match(validateEmailChange({ newEmail: 'n@x.test', currentPassword: '' }, 'a@x.test').currentPassword, /required/)
  assert.equal(isEmail(' a@b.co '), true)
  assert.equal(isEmail('a b@c.d'), false)
})

test('display name and feedback note limits', () => {
  assert.deepEqual(validateDisplayName({ full_name: 'Ada' }), {})
  assert.match(validateDisplayName({ full_name: ' ' }).full_name, /required/)
  assert.match(validateDisplayName({ full_name: 'x'.repeat(101) }).full_name, /at most 100/)
  assert.deepEqual(validateFeedbackNote({ admin_note: 'ok' }), {})
  assert.match(validateFeedbackNote({ admin_note: 'x'.repeat(2001) }).admin_note, /at most 2000/)
})

test('image uploads: type and 2 MB limit; SVG only for the logo', () => {
  const file = (type, size = 1000) => ({ type, size })
  assert.equal(validateImageFile(file('image/png'), 'avatar'), null)
  assert.equal(validateImageFile(file('image/webp'), 'avatar'), null)
  assert.match(validateImageFile(file('image/svg+xml'), 'avatar'), /PNG, JPEG, WEBP/)
  assert.equal(validateImageFile(file('image/svg+xml'), 'logo'), null)
  assert.match(validateImageFile(file('application/pdf'), 'logo'), /image/)
  assert.match(validateImageFile(file('image/png', 2 * 1024 * 1024 + 1)), /2 MB/)
  assert.equal(validateImageFile(file('image/png', 2 * 1024 * 1024)), null)
  assert.match(validateImageFile(null), /Choose/)
})
