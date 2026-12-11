import { formatNumber } from './format.js'

// Which saved notification preference controls which alert (default: show everything).
const ALERT_PREFERENCE = {
  maintenance: 'in_app_important_alerts',
  force_update: 'in_app_important_alerts',
  filters_incomplete: 'in_app_important_alerts',
  feedback: 'in_app_feedback',
  subscriptions_expiring: 'in_app_subscriptions',
}
const ALERT_LINK = { maintenance: '/app-config', force_update: '/app-config', filters_incomplete: '/filters', feedback: '/feedback', subscriptions_expiring: '/subscriptions' }

export function visibleAlerts(insights, usersLast7Days, preferences) {
  const wants = (key) => !preferences || preferences[key] !== false
  const alerts = insights.alerts.filter((a) => wants(ALERT_PREFERENCE[a.kind])).map((a) => ({ ...a, to: ALERT_LINK[a.kind] }))
  if (usersLast7Days > 0 && wants('in_app_new_users')) alerts.push({ kind: 'new_users', severity: 'info', message: `${formatNumber(usersLast7Days)} new user(s) registered in the last 7 days.`, to: '/users' })
  if (insights.referrals.last_7_days > 0 && wants('in_app_referrals')) alerts.push({ kind: 'referrals', severity: 'info', message: `${formatNumber(insights.referrals.last_7_days)} new referral(s) in the last 7 days.`, to: '/referrals' })
  return alerts
}
