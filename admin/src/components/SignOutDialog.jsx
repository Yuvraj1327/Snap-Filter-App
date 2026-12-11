import { useState } from 'react'

import { ConfirmDialog } from './ui/Modal.jsx'

// Signing out is always two clicks: the "Sign out" control opens this dialog, and only its
// "Sign out" button ends the session. Cancel, Escape or a click outside keeps the admin signed in.
export default function SignOutDialog({ onCancel, onSignOut }) {
  const [busy, setBusy] = useState(false)
  async function confirm() {
    setBusy(true)
    try {
      await onSignOut()
    } finally {
      setBusy(false)
    }
  }
  return (
    <ConfirmDialog title="Sign out?" confirmLabel="Sign out" busy={busy} onCancel={onCancel} onConfirm={confirm}>
      <p>You will be signed out of the admin panel and will need to sign in again.</p>
    </ConfirmDialog>
  )
}
