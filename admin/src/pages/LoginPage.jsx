import { useState } from 'react'
import { Navigate, useLocation } from 'react-router-dom'

import Button from '../components/ui/Button.jsx'
import { TextField } from '../components/ui/Form.jsx'
import { Notice } from '../components/ui/States.jsx'
import { missingEnvKeys } from '../config/env.js'
import { useAuth } from '../context/authContext.js'
import { errorMessage } from '../utils/errors.js'

export default function LoginPage() {
  const { status, notice, login } = useAuth()
  const location = useLocation()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState(null)
  const [busy, setBusy] = useState(false)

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

  const message = error ?? notice?.message

  return (
    <main className="login">
      <form className="card login__card form" onSubmit={submit} noValidate>
        <div className="login__title">
          <h1>Snap Filter Admin</h1>
          <p className="muted">Sign in with your administrator account</p>
        </div>
        {missingEnvKeys.length > 0 && <Notice tone="warning">Missing configuration: {missingEnvKeys.join(', ')} (see .env.example).</Notice>}
        {message && <Notice tone={error || notice?.kind === 'forbidden' ? 'danger' : 'warning'}>{message}</Notice>}
        <TextField label="Email" type="email" autoComplete="username" value={email} onChange={setEmail} />
        <TextField label="Password" type="password" autoComplete="current-password" value={password} onChange={setPassword} />
        <Button type="submit" variant="primary" loading={busy} disabled={missingEnvKeys.length > 0}>
          Sign in
        </Button>
      </form>
    </main>
  )
}
