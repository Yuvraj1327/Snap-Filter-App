import assert from 'node:assert/strict'
import { test } from 'node:test'

import { defaultRange, fillDays, rangeParams, validateRange } from './dateRange.js'
import { formatDuration, formatNumber, formatPrice, pageCount } from './format.js'
import { linePoints, niceMax, ticks, toPath } from './chart.js'
import { boolFilter, cleanParams, withFilter } from './query.js'

test('missing values render as an em dash, never as zero', () => {
  assert.equal(formatNumber(undefined), '—')
  assert.equal(formatNumber(null), '—')
  assert.equal(formatNumber(1234), '1,234')
  assert.equal(formatPrice(undefined, 'INR'), '—')
})

test('prices and durations', () => {
  assert.match(formatPrice(499, 'INR'), /499/)
  assert.equal(formatDuration(30), '1 month')
  assert.equal(formatDuration(365), '1 year')
  assert.equal(formatDuration(7), '7 days')
  assert.equal(pageCount(0, 20), 1)
  assert.equal(pageCount(41, 20), 3)
})

test('default range is the last 30 UTC days ending today', () => {
  assert.deepEqual(defaultRange(new Date('2026-12-10T23:30:00Z')), { from: '2026-11-11', to: '2026-12-10' })
})

test('range validation', () => {
  assert.equal(validateRange({ from: '2026-01-01', to: '2026-01-31' }), null)
  assert.match(validateRange({ from: '2026-02-01', to: '2026-01-01' }), /not be after/)
  assert.match(validateRange({ from: '', to: '2026-01-01' }), /both/)
  assert.match(validateRange({ from: '2020-01-01', to: '2026-01-01' }), /at most/)
  assert.deepEqual(rangeParams({ from: 'a', to: 'b' }), { date_from: 'a', date_to: 'b' })
})

test('fillDays pads missing days with 0 without altering real values', () => {
  const out = fillDays({ from: '2026-01-01', to: '2026-01-04' }, [{ day: '2026-01-02', count: 5 }])
  assert.deepEqual(out.map((p) => p.value), [0, 5, 0, 0])
})

test('chart geometry', () => {
  assert.equal(niceMax(0), 1)
  assert.equal(niceMax(7), 10)
  assert.equal(niceMax(130), 200)
  assert.deepEqual(ticks(100, 4), [0, 25, 50, 75, 100])
  const pts = linePoints([0, 10], 100, 50, 10)
  assert.deepEqual(pts, [{ x: 0, y: 50 }, { x: 100, y: 0 }])
  assert.equal(toPath(pts), 'M0.0,50.0 L100.0,0.0')
  assert.equal(linePoints([4], 100, 50, 4)[0].x, 50)
})

test('list-state helpers', () => {
  assert.deepEqual(withFilter({ page: 3, q: '' }, 'q', 'x'), { page: 1, q: 'x' })
  assert.deepEqual(cleanParams({ a: '', b: 0, c: false, d: undefined }), { b: 0, c: false })
  assert.equal(boolFilter('true'), true)
  assert.equal(boolFilter('false'), false)
  assert.equal(boolFilter(''), undefined)
})
