import { useState } from 'react'
import { Navigate, useLocation } from 'react-router-dom'

import Button from '../components/ui/Button.jsx'
import { TextField } from '../components/ui/Form.jsx'
import { Notice } from '../components/ui/States.jsx'
import { missingEnvKeys } from '../config/env.js'
import { useAuth } from '../context/authContext.js'
import { createSecurityService } from '../services/securityService.js'
import { supabaseAuth } from '../services/supabaseAuth.js'
import { errorMessage } from '../utils/errors.js'
import { isEmail } from '../utils/validation.js'

const security = createSecurityService({ auth: supabaseAuth, getEmail: () => null, getAccessToken: async () => null })

export default function LoginPage() {
  const { status, notice, login } = useAuth()
  const location = useLocation()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState(null)
  const [busy, setBusy] = useState(false)
  const [resetNote, setResetNote] = useState(null)

  if (status === 'signedIn') return <Navigate to={location.state?.from ?? '/'} replace />

  async function submit(event) {
    event.preventDefault()
    if (!email.trim() || !password) return setError('Enter your email and password.')
    setBusy(true)
    setError(null)
    try {
      await login(email, password)
    } catch (e) {
      setError(errorMessage(e))
    } finally {
      setBusy(false)
    }
  }

  async function forgotPassword() {
    setError(null)
    setResetNote(null)
    if (!isEmail(email)) return setError('Enter your email address above first, then choose "Forgot password?".')
    setBusy(true)
    try {
      await security.sendPasswordReset(email.trim())
      setResetNote('If that address belongs to an account, a reset link is on its way.')
    } catch (e) {
      setError(errorMessage(e))
    } finally {
      setBusy(false)
    }
  }

  const message = error ?? notice?.message

  return (
    <main className="login">
      <form className="card login__card form" onSubmit={submit} noValidate>
        <div className="login__title">
          <img className="login__logo" src="/logo.png" alt="New Looks" width="72" height="72" />
          <h1>New Looks Admin</h1>
          <p className="muted">Sign in with your administrator account</p>
        </div>
        {missingEnvKeys.length > 0 && <Notice tone="warning">Missing configuration: {missingEnvKeys.join(', ')} (see .env.example).</Notice>}
        {message && <Notice tone={error || notice?.kind === 'forbidden' ? 'danger' : 'warning'}>{message}</Notice>}
        <TextField label="Email" type="email" autoComplete="username" value={email} onChange={setEmail} />
        <TextField label="Password" type="password" autoComplete="current-password" value={password} onChange={setPassword} />
        {resetNote && <Notice tone="success">{resetNote}</Notice>}
        <Button type="submit" variant="primary" loading={busy} disabled={missingEnvKeys.length > 0}>
          Sign in
        </Button>
        <Button variant="ghost" size="sm" onClick={forgotPassword} disabled={busy || missingEnvKeys.length > 0}>
          Forgot password?
        </Button>
      </form>
    </main>
  )
}
