// Date-range handling for reports. The backend works in UTC calendar days
// (default: the last 30 days ending today).

const MAX_DAYS = 366

export function toIsoDay(date) {
  return date.toISOString().slice(0, 10)
}

export function defaultRange(today = new Date(), days = 30) {
  const end = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate()))
  const start = new Date(end)
  start.setUTCDate(start.getUTCDate() - (days - 1))
  return { from: toIsoDay(start), to: toIsoDay(end) }
}

// Returns an error message, or null when the range is acceptable.
export function validateRange({ from, to }) {
  if (!from || !to) return 'Choose both a start and an end date.'
  const a = Date.parse(`${from}T00:00:00Z`)
  const b = Date.parse(`${to}T00:00:00Z`)
  if (Number.isNaN(a) || Number.isNaN(b)) return 'Enter valid dates.'
  if (a > b) return 'The start date must not be after the end date.'
  if ((b - a) / 86_400_000 + 1 > MAX_DAYS) return `Choose a range of at most ${MAX_DAYS} days.`
  return null
}

export function rangeParams({ from, to }) {
  return { date_from: from, date_to: to }
}

// Fills days with no data with 0, so a chart's x axis is continuous and nothing is hidden.
export function fillDays({ from, to }, points, key = 'count') {
  const byDay = new Map(points.map((p) => [p.day, p[key]]))
  const out = []
  const end = Date.parse(`${to}T00:00:00Z`)
  for (let t = Date.parse(`${from}T00:00:00Z`); t <= end; t += 86_400_000) {
    const day = toIsoDay(new Date(t))
    out.push({ day, value: byDay.get(day) ?? 0 })
  }
  return out
}
