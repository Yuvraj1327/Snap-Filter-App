import assert from 'node:assert/strict'
import { test } from 'node:test'

import { userTrends } from './dashboard.js'
import { donutSegments, percentChange, percentOf, sumWindow } from './stats.js'

const rows = [
  { day: '2026-11-27', count: 9 }, // outside both windows
  { day: '2026-11-28', count: 2 }, { day: '2026-12-04', count: 3 }, // previous week (Nov 28 .. Dec 4)
  { day: '2026-12-05', count: 4 }, { day: '2026-12-11', count: 6 }, // this week (Dec 5 .. Dec 11)
]

test('sumWindow adds exactly the days of the window, inclusive at both ends', () => {
  assert.equal(sumWindow(rows, 'count', '2026-12-11', 7), 10)
  assert.equal(sumWindow(rows, 'count', '2026-12-11', 7, 7), 5)
  assert.equal(sumWindow(rows, 'count', '2026-12-11T18:13:00Z', 1), 6) // a full timestamp is fine
  assert.equal(sumWindow([], 'count', '2026-12-11', 7), 0)
  assert.equal(sumWindow(rows, 'missing', '2026-12-11', 7), 0)
})

test('percentChange only exists when there is an earlier value to compare with', () => {
  assert.equal(percentChange(10, 5), 100)
  assert.equal(percentChange(5, 10), -50)
  assert.equal(percentChange(5, 5), 0)
  assert.equal(percentChange(1, 0), null) // nothing before: no made-up "+100%"
  assert.equal(percentChange(0, 0), null)
  assert.equal(percentChange(undefined, 4), null)
})

test('percentOf is null for an empty total and rounds otherwise', () => {
  assert.equal(percentOf(1, 3), 33)
  assert.equal(percentOf(0, 4), 0)
  assert.equal(percentOf(0, 0), null)
  assert.equal(percentOf(3, 0), null)
})

test('donut segments split by value, and an empty total draws nothing', () => {
  const s = donutSegments([{ label: 'Top', value: 3 }, { label: 'Others', value: 1 }])
  assert.deepEqual(s.map((x) => [x.label, x.share, x.start, x.end]), [['Top', 0.75, 0, 0.75], ['Others', 0.25, 0.75, 1]])
  assert.deepEqual(donutSegments([{ label: 'a', value: 0 }, { label: 'b', value: 0 }]).map((x) => x.share), [0, 0])
  assert.equal(donutSegments([{ label: 'a', value: -5 }])[0].share, 0)
})

test('user trend badges: week over week from real daily rows; none when there is nothing to compare', () => {
  const insights = { registrations: rows, generated_at: '2026-12-11T18:00:00Z' }
  assert.deepEqual(userTrends({ total: 30, new_last_7_days: 10 }, insights), { totalUsers: { percent: 50 }, newUsers: { percent: 100 } })
  // First week of the product: every user is new and there is no previous week -> no badges at all.
  assert.deepEqual(userTrends({ total: 1, new_last_7_days: 1 }, { registrations: [{ day: '2026-12-11', count: 1 }], generated_at: '2026-12-11T18:00:00Z' }), { totalUsers: null, newUsers: null })
  assert.deepEqual(userTrends({ total: 1, new_last_7_days: 1 }, null), { totalUsers: null, newUsers: null })
})
