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
