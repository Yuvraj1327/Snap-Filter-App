// Display formatting. Nothing here invents data: missing values render as an em dash.

const DASH = '—'

export function formatNumber(value) {
  return typeof value === 'number' && Number.isFinite(value) ? value.toLocaleString('en-US') : DASH
}

export function formatDateTime(value) {
  if (!value) return DASH
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return DASH
  return date.toLocaleString('en-GB', { dateStyle: 'medium', timeStyle: 'short' })
}

export function formatDate(value) {
  if (!value) return DASH
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return DASH
  return date.toLocaleDateString('en-GB', { dateStyle: 'medium' })
}

// price_amount is stored as a whole-number amount in the currency's main unit.
export function formatPrice(amount, currency) {
  if (typeof amount !== 'number') return DASH
  try {
    return new Intl.NumberFormat('en-IN', { style: 'currency', currency, maximumFractionDigits: 2 }).format(amount)
  } catch {
    return `${amount} ${currency ?? ''}`.trim()
  }
}

export function formatDuration(days) {
  if (typeof days !== 'number') return DASH
  if (days % 365 === 0) return `${days / 365} year${days === 365 ? '' : 's'}`
  if (days % 30 === 0) return `${days / 30} month${days === 30 ? '' : 's'}`
  return `${days} day${days === 1 ? '' : 's'}`
}

export function titleCase(text) {
  return String(text ?? '')
    .replace(/[_-]+/g, ' ')
    .replace(/\b\w/g, (c) => c.toUpperCase())
}

export function pageCount(total, pageSize) {
  return Math.max(1, Math.ceil((total ?? 0) / pageSize))
}
