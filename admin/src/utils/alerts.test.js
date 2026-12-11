import assert from 'node:assert/strict'
import { test } from 'node:test'

import { visibleAlerts } from './alerts.js'

const insights = (alerts = [], referralsLast7 = 0) => ({ alerts, referrals: { last_7_days: referralsLast7 } })
const alert = (kind, severity = 'info') => ({ kind, severity, message: `${kind} message` })

test('without saved preferences every real alert is shown, with a link to where to act', () => {
  const out = visibleAlerts(insights([alert('maintenance', 'warning'), alert('feedback'), alert('filters_incomplete'), alert('subscriptions_expiring')]), 0, null)
  assert.deepEqual(out.map((a) => [a.kind, a.to]), [['maintenance', '/app-config'], ['feedback', '/feedback'], ['filters_incomplete', '/filters'], ['subscriptions_expiring', '/subscriptions']])
})

test('each preference switches off exactly its own alerts', () => {
  const all = { in_app_important_alerts: true, in_app_new_users: true, in_app_feedback: true, in_app_subscriptions: true, in_app_referrals: true }
  const raw = insights([alert('maintenance', 'warning'), alert('force_update'), alert('filters_incomplete'), alert('feedback'), alert('subscriptions_expiring')], 4)
  const kinds = (prefs, users = 2) => visibleAlerts(raw, users, prefs).map((a) => a.kind)

  assert.equal(kinds(all).length, 7)
  assert.deepEqual(kinds({ ...all, in_app_important_alerts: false }), ['feedback', 'subscriptions_expiring', 'new_users', 'referrals'])
  assert.ok(!kinds({ ...all, in_app_feedback: false }).includes('feedback'))
  assert.ok(!kinds({ ...all, in_app_subscriptions: false }).includes('subscriptions_expiring'))
  assert.ok(!kinds({ ...all, in_app_new_users: false }).includes('new_users'))
  assert.ok(!kinds({ ...all, in_app_referrals: false }).includes('referrals'))
})

test('"new users" and "referrals" highlights appear only when there really are some', () => {
  assert.deepEqual(visibleAlerts(insights([], 0), 0, null), [])
  const out = visibleAlerts(insights([], 3), 5, null)
  assert.match(out.find((a) => a.kind === 'new_users').message, /^5 new user/)
  assert.match(out.find((a) => a.kind === 'referrals').message, /^3 new referral/)
})
