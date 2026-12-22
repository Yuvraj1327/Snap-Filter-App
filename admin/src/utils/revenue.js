// Pure helpers behind the Revenue page. Revenue is DERIVED by the backend (store-verified subscriptions at their plan's reference
// price); these helpers only reshape what it returned. Currencies are never added together.

import { fillDays } from './dateRange.js'
import { formatNumber, formatPrice } from './format.js'

// [{ currency, amount }] -> "₹1,998.00 · $9.98". An empty list means nothing was recorded: shown as 0, not as a made-up amount.
export function formatTotals(totals) {
  if (!Array.isArray(totals) || totals.length === 0) return '0'
  return totals.map((t) => formatPrice(t.amount, t.currency)).join(' · ')
}

export const purchaseCount = (totals) => (Array.isArray(totals) ? totals.reduce((n, t) => n + (t.transactions ?? 0), 0) : 0)

export function purchasesHint(totals) {
  const n = purchaseCount(totals)
  return n === 0 ? 'No store purchases' : `${formatNumber(n)} store purchase${n === 1 ? '' : 's'}`
}

// Currencies present in the data, the one with the most money first (it is the chart's default).
export function currenciesOf(overview) {
  const all = [...(overview?.all_time ?? [])].sort((a, b) => b.amount - a.amount).map((t) => t.currency)
  const seen = new Set(all)
  for (const rows of [overview?.selected_range, overview?.yearly, overview?.monthly, overview?.daily]) {
    for (const r of rows ?? []) {
      if (seen.has(r.currency)) continue
      seen.add(r.currency)
      all.push(r.currency)
    }
  }
  return all
}

// Daily revenue of one currency over the range, with days that had no purchase at 0 so the x axis is continuous.
export function dailySeries(overview, currency) {
  const rows = (overview?.daily ?? []).filter((r) => r.currency === currency).map((r) => ({ day: r.day, amount: r.amount }))
  return fillDays({ from: overview.date_from, to: overview.date_to }, rows, 'amount')
}

export const monthlyItems = (overview, currency) =>
  (overview?.monthly ?? []).filter((r) => r.currency === currency).map((r) => ({ label: r.month, value: r.amount }))

export const yearlyItems = (overview, currency) =>
  (overview?.yearly ?? []).filter((r) => r.currency === currency).map((r) => ({ label: String(r.year), value: r.amount }))

export const PLATFORM_LABEL = { android: 'Google Play', ios: 'App Store' }
export const platformLabel = (p) => PLATFORM_LABEL[p] ?? '—'

export const platformItems = (overview, currency) =>
  (overview?.by_platform ?? []).filter((r) => r.currency === currency).map((r) => ({ label: platformLabel(r.platform), value: r.amount }))

export const planItems = (overview, currency) =>
  (overview?.by_plan ?? []).filter((r) => r.currency === currency).map((r) => ({ label: r.plan_name, value: r.amount }))

// ---- CSV report -------------------------------------------------------------------------------------------------------------
export const CSV_COLUMNS = ['Recorded at (UTC)', 'User email', 'Plan', 'Store', 'Store transaction ID', 'Status', 'Amount (plan reference price)', 'Currency', 'Amount basis']

// Spreadsheet formula injection: a cell that starts with = + - @ (or a tab / CR) is prefixed with an apostrophe so Excel and Sheets
// show it as text. Emails and store ids come from users and stores, so they are untrusted.
export function csvCell(value) {
  let text = value === null || value === undefined ? '' : String(value)
  if (/^[=+\-@\t\r]/.test(text)) text = `'${text}`
  return /[",\n\r]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text
}

export function transactionsToCsv(rows) {
  const lines = [CSV_COLUMNS.map(csvCell).join(',')]
  for (const t of rows) {
    lines.push(
      [new Date(t.recorded_at).toISOString(), t.user_email, t.plan_name, platformLabel(t.platform), t.store_transaction_id, t.status, t.amount, t.currency, t.amount_basis].map(csvCell).join(','),
    )
  }
  return `${lines.join('\r\n')}\r\n`
}

export const csvFilename = ({ from, to }) => `revenue-transactions_${from}_to_${to}.csv`

export const MAX_EXPORT_ROWS = 5000
