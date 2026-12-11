import { useMemo, useState } from 'react'

import Button from '../../components/ui/Button.jsx'
import { Card } from '../../components/ui/Card.jsx'
import { TextField } from '../../components/ui/Form.jsx'
import { ConfirmDialog } from '../../components/ui/Modal.jsx'
import { Notice } from '../../components/ui/States.jsx'
import { useAuth } from '../../context/authContext.js'
import { useAction } from '../../hooks/useAction.js'
import { createSecurityService } from '../../services/securityService.js'
import { supabaseAuth } from '../../services/supabaseAuth.js'
import { PASSWORD_MIN, validatePasswordChange } from '../../utils/validation.js'

function ChangePassword({ security }) {
  const empty = { currentPassword: '', newPassword: '', confirmPassword: '' }
  const [values, setValues] = useState(empty)
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validatePasswordChange(values)
    setErrors(problems)
    if (Object.keys(problems).length) return
    const done = await run(() => security.changePassword(values), 'Password changed', {
      onError: (e) => setErrors(e.code === 'invalid_credentials' ? { currentPassword: e.message } : {}),
    })
    if (done !== undefined) setValues(empty)
  }

  return (
    <Card title="Change password">
      <form className="form" onSubmit={submit} noValidate>
        <TextField label="Current password" type="password" autoComplete="current-password" value={values.currentPassword} onChange={set('currentPassword')} error={errors.currentPassword} />
        <TextField label="New password" type="password" autoComplete="new-password" value={values.newPassword} onChange={set('newPassword')} error={errors.newPassword} hint={`At least ${PASSWORD_MIN} characters.`} />
        <TextField label="Confirm new password" type="password" autoComplete="new-password" value={values.confirmPassword} onChange={set('confirmPassword')} error={errors.confirmPassword} />
        <div className="form__actions">
          <Button type="submit" variant="primary" loading={busy}>Change password</Button>
        </div>
      </form>
    </Card>
  )
}

function ResetByEmail({ security, email }) {
  const [sent, setSent] = useState(false)
  const { run, busy } = useAction()
  async function send() {
    const done = await run(() => security.sendPasswordReset())
    if (done !== undefined) setSent(true)
  }
  return (
    <Card title="Forgot your password?">
      <div className="stack" style={{ gap: 'var(--space-3)' }}>
        <p>We can email a secure reset link to <strong>{email}</strong>.</p>
        {sent && <Notice tone="success">If that address can receive email, a reset link is on its way. It expires after a short time.</Notice>}
        <div><Button onClick={send} loading={busy}>Email me a reset link</Button></div>
      </div>
    </Card>
  )
}

function Sessions({ security, logout }) {
  const [confirm, setConfirm] = useState(null) // 'others' | 'all'
  const { run, busy } = useAction()
  async function others() {
    const done = await run(() => security.signOutOtherSessions(), 'Signed out of all other sessions')
    if (done !== undefined) setConfirm(null)
  }
  return (
    <Card title="Sessions">
      <div className="stack" style={{ gap: 'var(--space-3)' }}>
        <p>Signed in on a shared or lost device? End every other session. You stay signed in here.</p>
        <div className="row">
          <Button onClick={() => setConfirm('others')}>Sign out other sessions</Button>
          <Button variant="danger" onClick={() => setConfirm('all')}>Sign out of this session</Button>
        </div>
        <p className="muted">Supabase does not list individual devices, so only these two actions are available.</p>
      </div>
      {confirm === 'others' && (
        <ConfirmDialog title="Sign out other sessions?" confirmLabel="Sign them out" busy={busy} onCancel={() => setConfirm(null)} onConfirm={others}>
          <p>Every other browser and device signed in to this account will be signed out. This session stays active.</p>
        </ConfirmDialog>
      )}
      {confirm === 'all' && (
        <ConfirmDialog title="Sign out?" confirmLabel="Sign out" onCancel={() => setConfirm(null)} onConfirm={logout}>
          <p>You will need to sign in again.</p>
        </ConfirmDialog>
      )}
    </Card>
  )
}

export default function SecuritySection() {
  const { email, logout, getAccessToken } = useAuth()
  const security = useMemo(() => createSecurityService({ auth: supabaseAuth, getEmail: () => email, getAccessToken }), [email, getAccessToken])
  return (
    <div className="stack">
      <ChangePassword security={security} />
      <ResetByEmail security={security} email={email} />
      <Sessions security={security} logout={logout} />
    </div>
  )
}
