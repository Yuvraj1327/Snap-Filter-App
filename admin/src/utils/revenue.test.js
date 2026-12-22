import assert from 'node:assert/strict'
import { test } from 'node:test'

import { csvCell, csvFilename, currenciesOf, dailySeries, formatTotals, monthlyItems, planItems, platformItems, purchasesHint, transactionsToCsv, yearlyItems } from './revenue.js'

const overview = {
  date_from: '2026-12-01',
  date_to: '2026-12-04',
  all_time: [{ currency: 'INR', amount: 500, transactions: 3 }, { currency: 'USD', amount: 900, transactions: 2 }],
  selected_range: [{ currency: 'INR', amount: 300, transactions: 2 }],
  daily: [{ day: '2026-12-02', currency: 'INR', amount: 100, transactions: 1 }, { day: '2026-12-04', currency: 'INR', amount: 200, transactions: 1 }, { day: '2026-12-03', currency: 'USD', amount: 9, transactions: 1 }],
  monthly: [{ month: '2026-11', currency: 'INR', amount: 200, transactions: 1 }, { month: '2026-12', currency: 'INR', amount: 300, transactions: 2 }, { month: '2026-12', currency: 'USD', amount: 9, transactions: 1 }],
  yearly: [{ year: 2026, currency: 'INR', amount: 500, transactions: 3 }, { year: 2024, currency: 'EUR', amount: 5, transactions: 1 }],
  by_platform: [{ platform: 'android', currency: 'INR', amount: 300, transactions: 2 }, { platform: 'ios', currency: 'USD', amount: 9, transactions: 1 }],
  by_plan: [{ plan_id: 'p', plan_name: 'Pro', currency: 'INR', amount: 300, transactions: 2 }],
}

test('totals keep each currency separate and never add them together', () => {
  assert.match(formatTotals(overview.all_time), /₹500\.00 · \$900\.00/)
  assert.equal(formatTotals([]), '0')
  assert.equal(formatTotals(undefined), '0')
})

test('the purchase count is a sum of real counts, and says so plainly when there are none', () => {
  assert.equal(purchasesHint(overview.all_time), '5 store purchases')
  assert.equal(purchasesHint([{ currency: 'INR', amount: 1, transactions: 1 }]), '1 store purchase')
  assert.equal(purchasesHint([]), 'No store purchases')
})

test('currencies: the one with the most money first, every other currency in the data still listed', () => {
  assert.deepEqual(currenciesOf(overview), ['USD', 'INR', 'EUR'])
  assert.deepEqual(currenciesOf({ all_time: [] }), [])
  assert.deepEqual(currenciesOf(null), [])
})

test('the daily series covers every day of the range, with 0 for days without a purchase', () => {
  assert.deepEqual(dailySeries(overview, 'INR'), [{ day: '2026-12-01', value: 0 }, { day: '2026-12-02', value: 100 }, { day: '2026-12-03', value: 0 }, { day: '2026-12-04', value: 200 }])
  assert.deepEqual(dailySeries(overview, 'USD').map((p) => p.value), [0, 0, 9, 0])
})

test('monthly, yearly and source lists are scoped to one currency', () => {
  assert.deepEqual(monthlyItems(overview, 'INR'), [{ label: '2026-11', value: 200 }, { label: '2026-12', value: 300 }])
  assert.deepEqual(yearlyItems(overview, 'EUR'), [{ label: '2024', value: 5 }])
  assert.deepEqual(platformItems(overview, 'INR'), [{ label: 'Google Play', value: 300 }])
  assert.deepEqual(platformItems(overview, 'USD'), [{ label: 'App Store', value: 9 }])
  assert.deepEqual(planItems(overview, 'INR'), [{ label: 'Pro', value: 300 }])
  assert.deepEqual(planItems(overview, 'USD'), [])
})

test('CSV cells are quoted when needed and spreadsheet formulas are neutralised', () => {
  assert.equal(csvCell('plain'), 'plain')
  assert.equal(csvCell('a,b'), '"a,b"')
  assert.equal(csvCell('say "hi"'), '"say ""hi"""')
  assert.equal(csvCell('line\nbreak'), '"line\nbreak"')
  for (const evil of ['=HYPERLINK("http://evil")', '+1+1', '-2+3', '@SUM(A1)', '\t=1']) assert.ok(csvCell(evil).replace(/^"/, '').startsWith("'"), evil)
  assert.equal(csvCell(null), '')
  assert.equal(csvCell(199), '199')
})

test('the CSV report has a header and one line per purchase, labelled as reference prices', () => {
  const csv = transactionsToCsv([{ recorded_at: '2026-12-02T10:00:00+00:00', user_email: '=cmd@evil.test', plan_name: 'Pro, Monthly', platform: 'android', store_transaction_id: 'GPA.1', status: 'active', amount: 199, currency: 'INR', amount_basis: 'plan_reference_price' }])
  const [header, line, end] = csv.split('\r\n')
  assert.match(header, /^Recorded at \(UTC\),User email,Plan,Store,Store transaction ID,Status,Amount \(plan reference price\),Currency,Amount basis$/)
  assert.equal(line, "2026-12-02T10:00:00.000Z,'=cmd@evil.test,\"Pro, Monthly\",Google Play,GPA.1,active,199,INR,plan_reference_price")
  assert.equal(end, '')
  assert.equal(transactionsToCsv([]).split('\r\n').length, 2) // header only
  assert.equal(csvFilename({ from: '2026-12-01', to: '2026-12-31' }), 'revenue-transactions_2026-12-01_to_2026-12-31.csv')
})
