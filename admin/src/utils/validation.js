// Client-side form validation. It mirrors the backend limits (app/schemas) to give
// instant feedback; the backend remains the authority and its 422 messages are
// shown next to the same fields (see `fieldErrors`).

const required = (value, label) => (String(value ?? '').trim() ? null : `${label} is required.`)
const max = (value, n, label) => (String(value ?? '').length > n ? `${label} must be at most ${n} characters.` : null)

function collect(entries) {
  const errors = {}
  for (const [field, message] of entries) if (message && !(field in errors)) errors[field] = message
  return errors
}

const isInt = (v) => /^-?\d+$/.test(String(v ?? '').trim())

function intInRange(value, label, min, maxValue) {
  if (!isInt(value)) return `${label} must be a whole number.`
  const n = Number(value)
  if (n < min || n > maxValue) return `${label} must be between ${min} and ${maxValue}.`
  return null
}

export function validateCategory(v) {
  return collect([
    ['name', required(v.name, 'Name') ?? max(v.name, 100, 'Name')],
    ['description', max(v.description, 1000, 'Description')],
    ['sort_order', intInRange(v.sort_order ?? 0, 'Sort order', 0, 100000)],
  ])
}

export function validateFilter(v) {
  return collect([
    ['name', required(v.name, 'Name') ?? max(v.name, 100, 'Name')],
    ['category_id', required(v.category_id, 'Category')],
    ['description', max(v.description, 1000, 'Description')],
    ['sort_order', intInRange(v.sort_order ?? 0, 'Sort order', 0, 100000)],
  ])
}

export function validatePlan(v) {
  return collect([
    ['name', required(v.name, 'Name') ?? max(v.name, 100, 'Name')],
    ['description', max(v.description, 1000, 'Description')],
    ['price_amount', intInRange(v.price_amount, 'Price', 0, 99_999_999)],
    ['currency_code', /^[A-Z]{3}$/.test(String(v.currency_code ?? '')) ? null : 'Use a 3-letter currency code, e.g. INR.'],
    ['duration_days', intInRange(v.duration_days, 'Duration', 1, 3660)],
    ['android_product_id', max(v.android_product_id, 200, 'Android product ID')],
    ['ios_product_id', max(v.ios_product_id, 200, 'iOS product ID')],
    ['sort_order', intInRange(v.sort_order ?? 0, 'Sort order', 0, 100000)],
  ])
}

export function validateNotification(v) {
  return collect([
    ['title', required(v.title, 'Title') ?? max(v.title, 200, 'Title')],
    ['body', required(v.body, 'Message') ?? max(v.body, 2000, 'Message')],
  ])
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

// Parses a pasted list of user IDs (comma / space / newline separated).
export function parseUserIds(text) {
  const ids = String(text ?? '')
    .split(/[\s,;]+/)
    .map((s) => s.trim())
    .filter(Boolean)
  const invalid = ids.filter((id) => !UUID.test(id))
  return { ids: [...new Set(ids)], invalid }
}

export function validateGrant(v) {
  return collect([
    ['user_id', UUID.test(String(v.user_id ?? '').trim()) ? null : 'Enter a valid user ID.'],
    ['plan_id', required(v.plan_id, 'Plan')],
    ['expires_at', v.expires_at && Number.isNaN(Date.parse(v.expires_at)) ? 'Enter a valid date.' : null],
  ])
}

// ---- settings / account ----------------------------------------------------

const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/
const HTTP_URL = /^https?:\/\/[^\s]+$/i
export const VERSION = /^\d{1,4}\.\d{1,4}\.\d{1,4}$/

export const isEmail = (value) => EMAIL.test(String(value ?? '').trim())

const optionalUrl = (value, label) => {
  const text = String(value ?? '').trim()
  if (!text) return null
  if (text.length > 500) return `${label} must be at most 500 characters.`
  return HTTP_URL.test(text) ? null : `${label} must start with http:// or https://.`
}
const optionalVersion = (value, label) => {
  const text = String(value ?? '').trim()
  return !text || VERSION.test(text) ? null : `${label} must look like 1.4.0.`
}
const versionParts = (v) => String(v).split('.').map(Number)
function versionAbove(a, b) {
  const [x, y] = [versionParts(a), versionParts(b)]
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] > y[i]
  return false
}

export function validateAppSettings(v) {
  const entries = [
    ['app_name', required(v.app_name, 'App name') ?? max(v.app_name, 100, 'App name')],
    ['support_email', !String(v.support_email ?? '').trim() || isEmail(v.support_email) ? null : 'Enter a valid email address.'],
    ['website_url', optionalUrl(v.website_url, 'Website')],
    ['facebook_url', optionalUrl(v.facebook_url, 'Facebook link')],
    ['instagram_url', optionalUrl(v.instagram_url, 'Instagram link')],
    ['twitter_url', optionalUrl(v.twitter_url, 'X / Twitter link')],
    ['youtube_url', optionalUrl(v.youtube_url, 'YouTube link')],
    ['terms_url', optionalUrl(v.terms_url, 'Terms URL')],
    ['privacy_url', optionalUrl(v.privacy_url, 'Privacy URL')],
    ['store_url_android', optionalUrl(v.store_url_android, 'Play Store link')],
    ['store_url_ios', optionalUrl(v.store_url_ios, 'App Store link')],
    ['maintenance_message', max(v.maintenance_message, 500, 'Message')],
    ['update_message', max(v.update_message, 500, 'Message')],
  ]
  for (const key of ['min_supported_version_android', 'min_supported_version_ios', 'latest_version_android', 'latest_version_ios']) {
    entries.push([key, optionalVersion(v[key], 'Version')])
  }
  const errors = collect(entries)
  for (const platform of ['android', 'ios']) {
    const low = String(v[`min_supported_version_${platform}`] ?? '').trim()
    const high = String(v[`latest_version_${platform}`] ?? '').trim()
    if (!errors[`min_supported_version_${platform}`] && !errors[`latest_version_${platform}`] && low && high && versionAbove(low, high)) {
      errors[`min_supported_version_${platform}`] = 'The minimum supported version cannot be above the latest version.'
    }
  }
  if (v.force_update && !String(v.latest_version_android ?? '').trim() && !String(v.latest_version_ios ?? '').trim()) {
    errors.force_update = 'Set the latest version of at least one platform before forcing an update.'
  }
  return errors
}

export function validateLanguage(v, { isNew = true } = {}) {
  return collect([
    ['code', isNew ? (/^[a-z]{2,3}(-[A-Za-z0-9]{2,8})?$/.test(String(v.code ?? '').trim()) ? null : 'Use a language code like "en", "hi" or "pt-BR".') : null],
    ['name', required(v.name, 'Name') ?? max(v.name, 100, 'Name')],
    ['native_name', max(v.native_name, 100, 'Native name')],
    ['sort_order', intInRange(v.sort_order ?? 0, 'Sort order', 0, 100000)],
  ])
}

export const PASSWORD_MIN = 8

export function validatePasswordChange(v) {
  return collect([
    ['currentPassword', required(v.currentPassword, 'Current password')],
    ['newPassword', !v.newPassword ? 'New password is required.' : v.newPassword.length < PASSWORD_MIN ? `Use at least ${PASSWORD_MIN} characters.` : v.newPassword === v.currentPassword ? 'The new password must be different from the current one.' : null],
    ['confirmPassword', v.confirmPassword === v.newPassword ? null : 'The passwords do not match.'],
  ])
}

export function validateEmailChange(v, currentEmail) {
  return collect([
    ['newEmail', !String(v.newEmail ?? '').trim() ? 'Enter the new email address.' : !isEmail(v.newEmail) ? 'Enter a valid email address.' : String(v.newEmail).trim().toLowerCase() === String(currentEmail ?? '').toLowerCase() ? 'That is already your email address.' : null],
    ['currentPassword', required(v.currentPassword, 'Current password')],
  ])
}

export function validateNewPassword(v) {
  return collect([
    ['newPassword', !v.newPassword ? 'New password is required.' : v.newPassword.length < PASSWORD_MIN ? `Use at least ${PASSWORD_MIN} characters.` : null],
    ['confirmPassword', v.confirmPassword === v.newPassword ? null : 'The passwords do not match.'],
  ])
}

export function validateDisplayName(v) {
  return collect([['full_name', required(v.full_name, 'Display name') ?? max(v.full_name, 100, 'Display name')]])
}

const AVATAR_TYPES = ['image/png', 'image/jpeg', 'image/webp']
export const MAX_IMAGE_BYTES = 2 * 1024 * 1024

// kind: 'avatar' (png/jpeg/webp) or 'logo' (also svg). Returns a message or null.
export function validateImageFile(file, kind = 'avatar') {
  if (!file) return 'Choose an image first.'
  const allowed = kind === 'logo' ? [...AVATAR_TYPES, 'image/svg+xml'] : AVATAR_TYPES
  if (!allowed.includes(file.type)) return `Use a ${allowed.map((t) => t.split('/')[1].replace('svg+xml', 'svg').toUpperCase()).join(', ')} image.`
  if (file.size > MAX_IMAGE_BYTES) return 'The image must be 2 MB or smaller.'
  return null
}

export function validateFeedbackNote(v) {
  return collect([['admin_note', max(v.admin_note, 2000, 'Note')]])
}
