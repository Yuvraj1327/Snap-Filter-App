import { useState } from 'react'

import Button from '../../components/ui/Button.jsx'
import { Card } from '../../components/ui/Card.jsx'
import { ErrorState, Notice } from '../../components/ui/States.jsx'
import { Skeleton } from '../../components/ui/Skeleton.jsx'
import Toggle from '../../components/ui/Toggle.jsx'
import { useProfile } from '../../context/profileContext.js'
import { useAction } from '../../hooks/useAction.js'
import { useResource } from '../../hooks/useResource.js'
import { accountService } from '../../services/accountService.js'

const IN_APP = [
  ['in_app_important_alerts', 'Important alerts', 'Maintenance and forced-update status, filters missing files.'],
  ['in_app_new_users', 'New users', 'Show new registrations on the dashboard.'],
  ['in_app_feedback', 'Feedback & support', 'Show open feedback waiting for a reply.'],
  ['in_app_subscriptions', 'Subscriptions', 'Show subscriptions that are about to expire.'],
  ['in_app_referrals', 'Referrals', 'Show new referrals on the dashboard.'],
]
const EMAIL = [
  ['email_important_alerts', 'Important alerts'],
  ['email_new_users', 'New users'],
  ['email_feedback', 'Feedback & support'],
  ['email_subscriptions', 'Subscriptions'],
]
const KEYS = [...IN_APP.map((r) => r[0]), 'email_enabled', ...EMAIL.map((r) => r[0])]

function Form({ saved, onSaved }) {
  const [values, setValues] = useState(() => Object.fromEntries(KEYS.map((k) => [k, saved[k]])))
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))
  const dirty = KEYS.some((k) => values[k] !== saved[k])

  async function save(event) {
    event.preventDefault()
    const next = await run(() => accountService.savePreferences(values), 'Notification preferences saved')
    if (next) onSaved(next)
  }

  return (
    <form className="stack" onSubmit={save}>
      <Card title="In this panel">
        <p className="muted" style={{ marginBottom: 16 }}>Choose which highlights the dashboard shows you.</p>
        <div className="toggle-list">
          {IN_APP.map(([key, label, hint]) => <Toggle key={key} label={label} hint={hint} checked={values[key]} onChange={set(key)} />)}
        </div>
      </Card>
      <Card title="By email">
        {!saved.email_delivery_configured && <div style={{ marginBottom: 16 }}><Notice tone="warning">Email delivery is not set up on the server yet. Your choices are saved, but no emails are sent until it is.</Notice></div>}
        <div className="toggle-list">
          <Toggle label="Send me email notifications" checked={values.email_enabled} onChange={set('email_enabled')} />
          {EMAIL.map(([key, label]) => <Toggle key={key} label={label} checked={values[key]} onChange={set(key)} disabled={!values.email_enabled} />)}
        </div>
      </Card>
      <div className="form__actions">
        <Button onClick={() => setValues(Object.fromEntries(KEYS.map((k) => [k, saved[k]])))} disabled={busy || !dirty}>Discard</Button>
        <Button type="submit" variant="primary" loading={busy} disabled={!dirty}>Save preferences</Button>
      </div>
    </form>
  )
}

export default function NotificationsSection() {
  const { setPreferences } = useProfile()
  const { data, error, reload } = useResource((signal) => accountService.getPreferences({ signal }), [])
  const [override, setOverride] = useState(null)
  const saved = override ?? data
  if (error && !saved) return <ErrorState error={error} onRetry={reload} />
  if (!saved) return <div role="status" aria-label="Loading"><Skeleton height={200} /></div>
  return <Form key={JSON.stringify(saved)} saved={saved} onSaved={(next) => (setOverride(next), setPreferences(next))} />
}
