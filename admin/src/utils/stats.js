// Small, pure helpers behind the dashboard figures. They only reshape numbers the backend
// returned; none of them invents a value (a missing comparison gives null, shown as nothing).

const DAY = 86_400_000
const isoDay = (ms) => new Date(ms).toISOString().slice(0, 10)

// Sum of `key` over `days` days ending `offset` days before `endIso` (inclusive end).
// sumWindow(rows, 'count', '2026-12-11', 7)    -> Dec 5..11
// sumWindow(rows, 'count', '2026-12-11', 7, 7) -> Nov 28..Dec 4 (the week before)
export function sumWindow(rows, key, endIso, days, offset = 0) {
  const end = Date.parse(`${endIso.slice(0, 10)}T00:00:00Z`) - offset * DAY
  const from = isoDay(end - (days - 1) * DAY)
  const to = isoDay(end)
  return rows.reduce((n, r) => (r.day >= from && r.day <= to ? n + (r[key] ?? 0) : n), 0)
}

// Whole-number % change, or null when there is nothing to compare with (previous <= 0).
export function percentChange(current, previous) {
  if (!(previous > 0) || typeof current !== 'number') return null
  return Math.round(((current - previous) / previous) * 100)
}

// part / total as a whole-number %, or null when total is 0.
export function percentOf(part, total) {
  if (!(total > 0) || typeof part !== 'number') return null
  return Math.round((part / total) * 100)
}

// Segments for a donut: [{ label, value }] -> [{ label, value, share (0..1), start, end }].
// All shares are 0 when the total is 0, so an empty donut draws only its track.
export function donutSegments(items) {
  const total = items.reduce((n, i) => n + Math.max(0, i.value), 0)
  let cursor = 0
  return items.map((item) => {
    const share = total > 0 ? Math.max(0, item.value) / total : 0
    const segment = { ...item, share, start: cursor, end: cursor + share }
    cursor += share
    return segment
  })
}
