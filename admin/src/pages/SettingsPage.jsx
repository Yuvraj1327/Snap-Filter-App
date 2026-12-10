import { Card, PageHeader } from '../components/ui/Card.jsx'
import { Badge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Notice } from '../components/ui/States.jsx'
import { env } from '../config/env.js'
import { useAuth } from '../context/authContext.js'

// Basic, read-only account information. Passwords and profile data are managed in
// Supabase Auth, and the backend exposes no admin-self-service endpoints, so nothing
// here is editable.
export default function SettingsPage() {
  const { email, admin, logout } = useAuth()
  return (
    <div className="stack">
      <PageHeader title="Settings" description="Your administrator account" />
      <Card title="Account">
        <dl style={{ display: 'grid', gridTemplateColumns: 'max-content 1fr', gap: '10px 24px', margin: 0 }}>
          <dt className="muted">Email</dt>
          <dd style={{ margin: 0 }}>{email ?? '—'}</dd>
          <dt className="muted">Role</dt>
          <dd style={{ margin: 0 }}>
            <Badge tone="info">{admin?.role ?? '—'}</Badge>
          </dd>
          <dt className="muted">User ID</dt>
          <dd style={{ margin: 0 }}>
            <code>{admin?.user_id ?? '—'}</code>
          </dd>
          <dt className="muted">Environment</dt>
          <dd style={{ margin: 0 }}>{env.appEnv}</dd>
          <dt className="muted">API</dt>
          <dd style={{ margin: 0 }}>
            <code>{env.apiBaseUrl}</code>
          </dd>
        </dl>
      </Card>
      <Notice>To change your password or email, use the Supabase Auth account flow. This panel does not edit credentials.</Notice>
      <div>
        <Button onClick={logout}>Sign out</Button>
      </div>
    </div>
  )
}
