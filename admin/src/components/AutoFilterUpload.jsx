import { useState } from 'react'

import { Badge } from './ui/Badge.jsx'
import Button from './ui/Button.jsx'
import { Field, SelectField, TextField } from './ui/Form.jsx'
import { ConfirmDialog, Modal } from './ui/Modal.jsx'
import { Notice } from './ui/States.jsx'
import { useToast } from './ui/toastContext.js'
import { useAction } from '../hooks/useAction.js'
import { filtersService } from '../services/filtersService.js'
import { canPublish, KIND_OPTIONS, kindLabel, reviewNotes, validateFilterPicture } from '../utils/autoFilter.js'
import { errorMessage } from '../utils/errors.js'

// Upload picture -> automatic processing -> preview -> Publish. There is nothing to align: the backend
// detects hairstyle / beard, crops and optimises the picture, makes the thumbnail and preview and
// calculates the placement. The filter exists as an inactive draft until Publish.
export default function AutoFilterUpload({ onClose, onChanged }) {
  const toast = useToast()
  const { run, busy } = useAction()
  const [file, setFile] = useState(null)
  const [error, setError] = useState(null)
  const [result, setResult] = useState(null) // the processed (inactive) filter
  const [name, setName] = useState('')
  const [kind, setKind] = useState('')
  const [discarding, setDiscarding] = useState(false)
  const [typeChecked, setTypeChecked] = useState(false)

  async function process() {
    const problem = validateFilterPicture(file)
    setError(problem)
    if (problem) return
    const created = await run(() => filtersService.autoUpload(file), null, { onError: (e) => setError(errorMessage(e)) })
    if (created) {
      setResult(created)
      setName(created.name)
      setKind(created.kind ?? '')
      setTypeChecked(false)
      onChanged()
    }
  }

  async function changeKind(next) {
    setKind(next)
    if (!result || next === result.kind) return
    // The backend swaps the alignment and redraws the preview for the corrected type.
    const updated = await run(() => filtersService.setKind(result.id, next))
    if (updated) {
      setResult(updated)
      onChanged()
    } else {
      setKind(result.kind ?? '')
    }
  }

  async function publish() {
    const live = await run(() => filtersService.publish(result, { name: name.trim(), kind }), 'Filter published')
    if (live) {
      onChanged()
      onClose()
    }
  }

  async function discard() {
    const done = await run(() => filtersService.remove(result.id), 'Draft discarded')
    setDiscarding(false)
    if (done !== undefined) {
      setResult(null)
      setFile(null)
      onChanged()
    }
  }

  function close() {
    if (result) toast.info('Saved as an inactive draft. Enable it from the list when you are ready.')
    onClose()
  }

  const notes = reviewNotes(result)

  if (!result) {
    return (
      <Modal
        title="Upload filter"
        onClose={busy ? () => {} : onClose}
        footer={
          <>
            <Button onClick={onClose} disabled={busy}>Cancel</Button>
            <Button variant="primary" onClick={process} loading={busy} disabled={!file}>Upload and process</Button>
          </>
        }
      >
        <div className="stack">
          <Notice>
            Upload one hairstyle or beard picture (PNG or WebP with a transparent background). The system detects the
            type, trims and optimises it, and aligns it to the face automatically. There is nothing to adjust.
          </Notice>
          <Field label="Picture" hint="PNG or WebP, transparent background, up to 8 MB." error={error}>
            {(a11y) => (
              <input
                className="input"
                type="file"
                accept="image/png,image/webp"
                onChange={(e) => (setFile(e.target.files?.[0] ?? null), setError(null))}
                disabled={busy}
                {...a11y}
              />
            )}
          </Field>
          {busy && <p className="muted" role="status">Processing the picture...</p>}
        </div>
      </Modal>
    )
  }

  return (
    <Modal
      title="Check and publish"
      wide
      onClose={busy ? () => {} : close}
      footer={
        <>
          <Button variant="danger" onClick={() => setDiscarding(true)} disabled={busy}>Discard</Button>
          <Button onClick={close} disabled={busy}>Keep as draft</Button>
          <Button variant="primary" onClick={publish} loading={busy} disabled={!canPublish({ name, needsReview: notes.needsReview, typeChecked })}>Publish</Button>
        </>
      }
    >
      <div className="stack">
        {notes.needsReview && (
          <Notice tone="warning">
            The system is not sure what this picture is. Please check the type below before publishing.
          </Notice>
        )}
        {notes.warnings.filter((w) => !w.startsWith('Not sure')).map((w) => (
          <Notice key={w} tone="warning">{w}</Notice>
        ))}
        <div className="row" style={{ alignItems: 'flex-start', gap: 'var(--space-4)', flexWrap: 'wrap' }}>
          {result.preview_url ? (
            <img src={result.preview_url} alt={`Automatic preview of ${result.name}`} style={{ maxWidth: 320, width: '100%', borderRadius: 12 }} />
          ) : (
            <p className="muted">No preview available.</p>
          )}
          <div className="stack" style={{ flex: 1, minWidth: 220 }}>
            <TextField label="Name" value={name} onChange={setName} maxLength={100} />
            <SelectField label="Type" value={kind} onChange={changeKind} options={KIND_OPTIONS} disabled={busy} hint="Detected automatically. Change it only if it is wrong." />
            {notes.needsReview && (
              <label className="row" style={{ gap: 'var(--space-2)', alignItems: 'center' }}>
                <input type="checkbox" checked={typeChecked} onChange={(e) => setTypeChecked(e.target.checked)} disabled={busy} />
                <span>I checked the type: this is a {kindLabel(kind).toLowerCase()}</span>
              </label>
            )}
            <p className="muted">
              Detected as <Badge tone={notes.needsReview ? 'warning' : 'success'}>{kindLabel(result.kind)}</Badge> in the{' '}
              <strong>{result.category_name}</strong> category. The preview shows how the picture will sit on a face.
              The preview uses a standard face; real faces can differ slightly, and sideways head angles are approximate.
            </p>
          </div>
        </div>
      </div>
      {discarding && (
        <ConfirmDialog title="Discard this draft?" confirmLabel="Discard" busy={busy} onCancel={() => setDiscarding(false)} onConfirm={discard}>
          <p>The processed picture, thumbnail and preview will be deleted. Nothing was published.</p>
        </ConfirmDialog>
      )}
    </Modal>
  )
}
