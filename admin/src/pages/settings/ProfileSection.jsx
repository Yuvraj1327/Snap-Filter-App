import { useRef, useState } from 'react'

import Button from '../../components/ui/Button.jsx'
import { Badge } from '../../components/ui/Badge.jsx'
import { Card } from '../../components/ui/Card.jsx'
import { Field, TextField } from '../../components/ui/Form.jsx'
import { ConfirmDialog } from '../../components/ui/Modal.jsx'
import { Notice } from '../../components/ui/States.jsx'
import { useAuth } from '../../context/authContext.js'
import { useProfile } from '../../context/profileContext.js'
import { useAction } from '../../hooks/useAction.js'
import { accountService } from '../../services/accountService.js'
import { supabaseAuth } from '../../services/supabaseAuth.js'
import { createSecurityService } from '../../services/securityService.js'
import { errorMessage, fieldErrors } from '../../utils/errors.js'
import { formatDateTime } from '../../utils/format.js'
import { validateDisplayName, validateEmailChange, validateImageFile } from '../../utils/validation.js'

function PictureAndName({ profile, reload }) {
  const [name, setName] = useState(profile.full_name ?? '')
  const [errors, setErrors] = useState({})
  const [file, setFile] = useState(null)
  const [fileError, setFileError] = useState(null)
  const [removing, setRemoving] = useState(false)
  const fileRef = useRef(null)
  const nameAction = useAction()
  const pictureAction = useAction()
  const initial = (profile.full_name || profile.email || 'A')[0].toUpperCase()

  async function saveName(event) {
    event.preventDefault()
    const problems = validateDisplayName({ full_name: name })
    setErrors(problems)
    if (Object.keys(problems).length) return
    const saved = await nameAction.run(() => accountService.updateProfile({ full_name: name.trim() }), 'Display name saved', { onError: (e) => setErrors(fieldErrors(e)) })
    if (saved) reload()
  }
  async function upload() {
    const problem = validateImageFile(file, 'avatar')
    setFileError(problem)
    if (problem) return
    const saved = await pictureAction.run(() => accountService.uploadAvatar(file), 'Profile picture updated', { onError: (e) => setFileError(errorMessage(e)) })
    if (saved) {
      setFile(null)
      if (fileRef.current) fileRef.current.value = ''
      reload()
    }
  }
  async function remove() {
    const done = await pictureAction.run(() => accountService.removeAvatar(), 'Profile picture removed')
    setRemoving(false)
    if (done) reload()
  }

  return (
    <Card title="Profile">
      <div className="stack">
        <div className="row" style={{ alignItems: 'flex-start', gap: 'var(--space-5)' }}>
          {profile.avatar_url ? <img className="avatar avatar--lg" src={profile.avatar_url} alt="Your profile picture" /> : <span className="avatar avatar--lg" aria-hidden="true">{initial}</span>}
          <div className="stack" style={{ gap: 'var(--space-3)', flex: 1, minWidth: 220 }}>
            <Field label="Profile picture" hint="PNG, JPEG or WebP, up to 2 MB." error={fileError}>
              {(a11y) => <input ref={fileRef} className="input" type="file" accept="image/png,image/jpeg,image/webp" onChange={(e) => (setFile(e.target.files?.[0] ?? null), setFileError(null))} {...a11y} />}
            </Field>
            <div className="row">
              <Button variant="primary" onClick={upload} loading={pictureAction.busy} disabled={!file}>Upload picture</Button>
              {profile.avatar_path && <Button variant="danger" onClick={() => setRemoving(true)} disabled={pictureAction.busy}>Remove picture</Button>}
            </div>
          </div>
        </div>
        <form className="form" onSubmit={saveName} noValidate>
          <TextField label="Display name" value={name} onChange={setName} error={errors.full_name} maxLength={100} autoComplete="name" />
          <div className="form__actions">
            <Button type="submit" variant="primary" loading={nameAction.busy} disabled={name.trim() === (profile.full_name ?? '')}>Save name</Button>
          </div>
        </form>
      </div>
      {removing && (
        <ConfirmDialog title="Remove your profile picture?" confirmLabel="Remove" busy={pictureAction.busy} onCancel={() => setRemoving(false)} onConfirm={remove}>
          <p>The picture will be deleted. Your initial is shown instead.</p>
        </ConfirmDialog>
      )}
    </Card>
  )
}

function ChangeEmail({ email }) {
  const { getAccessToken } = useAuth()
  const security = createSecurityService({ auth: supabaseAuth, getEmail: () => email, getAccessToken })
  const [values, setValues] = useState({ newEmail: '', currentPassword: '' })
  const [errors, setErrors] = useState({})
  const [sentTo, setSentTo] = useState(null)
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateEmailChange(values, email)
    setErrors(problems)
    if (Object.keys(problems).length) return
    const target = await run(() => security.changeEmail(values), undefined, { onError: (e) => setErrors(e.code === 'invalid_credentials' ? { currentPassword: e.message } : {}) })
    if (target) {
      setSentTo(target)
      setValues({ newEmail: '', currentPassword: '' })
    }
  }

  return (
    <Card title="Email address">
      <form className="form" onSubmit={submit} noValidate>
        <p>Signed in as <strong>{email}</strong>.</p>
        {sentTo && <Notice tone="success">We sent a confirmation link to <strong>{sentTo}</strong>. Your email changes only after you open it. Until then, keep signing in with <strong>{email}</strong>.</Notice>}
        <TextField label="New email address" type="email" autoComplete="email" value={values.newEmail} onChange={set('newEmail')} error={errors.newEmail} />
        <TextField label="Current password" type="password" autoComplete="current-password" value={values.currentPassword} onChange={set('currentPassword')} error={errors.currentPassword} hint="Required to confirm it is you." />
        <div className="form__actions">
          <Button type="submit" variant="primary" loading={busy}>Send confirmation link</Button>
        </div>
      </form>
    </Card>
  )
}

export default function ProfileSection() {
  const { email, admin } = useAuth()
  const { profile, reload } = useProfile()
  return (
    <div className="stack">
      {profile ? <PictureAndName key={`${profile.full_name}|${profile.avatar_path}`} profile={profile} reload={reload} /> : <Card title="Profile"><span className="muted">Loading your profile…</span></Card>}
      <Card title="Account details">
        <dl className="dl">
          <dt className="muted">Email</dt>
          <dd>{profile?.email ?? email ?? '—'}</dd>
          <dt className="muted">Role</dt>
          <dd><Badge tone="info">{admin?.role ?? '—'}</Badge></dd>
          <dt className="muted">User ID</dt>
          <dd><code>{admin?.user_id ?? '—'}</code></dd>
          <dt className="muted">Member since</dt>
          <dd>{formatDateTime(profile?.created_at)}</dd>
        </dl>
      </Card>
      <ChangeEmail email={profile?.email ?? email} />
    </div>
  )
}
