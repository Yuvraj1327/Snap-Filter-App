import { useState } from 'react'
import { Link } from 'react-router-dom'

import Button from '../components/ui/Button.jsx'
import { TextField } from '../components/ui/Form.jsx'
import { Notice } from '../components/ui/States.jsx'
import { createSecurityService, readRecoveryToken } from '../services/securityService.js'
import { supabaseAuth } from '../services/supabaseAuth.js'
import { errorMessage } from '../utils/errors.js'
import { PASSWORD_MIN, validateNewPassword } from '../utils/validation.js'

const security = createSecurityService({ auth: supabaseAuth, getEmail: () => null, getAccessToken: async () => null })

export default function ResetPasswordPage() {
  const [token] = useState(() => {
    if (typeof window === 'undefined') return null
    const found = readRecoveryToken(window.location.hash)
    if (found) window.history.replaceState(null, '', window.location.pathname) // keep the token out of the address bar and history
    return found
  })
  const [values, setValues] = useState({ newPassword: '', confirmPassword: '' })
  const [errors, setErrors] = useState({})
  const [error, setError] = useState(null)
  const [done, setDone] = useState(false)
  const [busy, setBusy] = useState(false)
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateNewPassword(values)
    setErrors(problems)
    if (Object.keys(problems).length) return
    setBusy(true)
    setError(null)
    try {
      await security.resetPasswordWithToken(token, values.newPassword)
      setDone(true)
    } catch (e) {
      setError(errorMessage(e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <main className="login">
      <form className="card login__card form" onSubmit={submit} noValidate>
        <div className="login__title">
          <img className="login__logo" src="/logo.png" alt="New Looks" width="72" height="72" />
          <h1>Reset password</h1>
          <p className="muted">Choose a new password for your administrator account</p>
        </div>
        {done ? (
          <>
            <Notice tone="success">Your password has been changed. You can sign in with it now.</Notice>
            <Link className="btn btn--primary" to="/login">Go to sign in</Link>
          </>
        ) : !token ? (
          <>
            <Notice tone="warning">This reset link is missing or has expired. Request a new one from the sign-in page or from Settings → Security.</Notice>
            <Link className="btn" to="/login">Back to sign in</Link>
          </>
        ) : (
          <>
            {error && <Notice tone="danger">{error}</Notice>}
            <TextField label="New password" type="password" autoComplete="new-password" value={values.newPassword} onChange={set('newPassword')} error={errors.newPassword} hint={`At least ${PASSWORD_MIN} characters.`} />
            <TextField label="Confirm new password" type="password" autoComplete="new-password" value={values.confirmPassword} onChange={set('confirmPassword')} error={errors.confirmPassword} />
            <Button type="submit" variant="primary" loading={busy}>Set new password</Button>
          </>
        )}
      </form>
    </main>
  )
}
