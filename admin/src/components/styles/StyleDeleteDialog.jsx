import { useState } from 'react'

import { TextField } from '../ui/Form.jsx'
import { ConfirmDialog } from '../ui/Modal.jsx'
import { useAction } from '../../hooks/useAction.js'
import { deleteConfirmed } from '../../utils/styles.js'

// Deleting removes the record AND its stored files, and cannot be undone. The admin must type the item's name; the backend asks
// for the same name again, so a stray API call cannot delete anything either.
export default function StyleDeleteDialog({ item, section, service, onClose, onDeleted }) {
  const { run, busy } = useAction()
  const [typed, setTyped] = useState('')

  async function confirm() {
    const done = await run(() => service.remove(item), `${section.singular[0].toUpperCase()}${section.singular.slice(1)} deleted`)
    if (done !== undefined) onDeleted()
  }

  return (
    <ConfirmDialog title={`Delete ${section.singular}?`} confirmLabel="Delete permanently" busy={busy} confirmDisabled={!deleteConfirmed(item, typed)} onCancel={onClose} onConfirm={confirm}>
      <div className="stack">
        <p>
          <strong>{item.name}</strong> and its stored files (3D model, thumbnail, preview) will be permanently deleted. This cannot be undone.
          {item.is_active && ' It is published and will disappear from the app.'}
        </p>
        <TextField label={`Type "${item.name}" to confirm`} value={typed} onChange={setTyped} autoComplete="off" disabled={busy} />
      </div>
    </ConfirmDialog>
  )
}
