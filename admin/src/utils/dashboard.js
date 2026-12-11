import { percentChange, sumWindow } from './stats.js'

// Week-over-week comparison from the daily registrations the backend returned; null (no badge)
// when there is no earlier week to compare with.
export function userTrends(users, insights) {
  const rows = insights?.registrations
  const end = insights?.generated_at
  const newUsers = rows && end ? percentChange(sumWindow(rows, 'count', end, 7), sumWindow(rows, 'count', end, 7, 7)) : null
  const before = users.total - users.new_last_7_days
  const totalUsers = percentChange(users.total, before)
  return { totalUsers: totalUsers === null ? null : { percent: totalUsers }, newUsers: newUsers === null ? null : { percent: newUsers } }
}
