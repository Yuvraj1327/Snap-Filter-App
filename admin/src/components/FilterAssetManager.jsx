import { useState } from 'react'

import { Badge } from './ui/Badge.jsx'
import Button from './ui/Button.jsx'
import { Field } from './ui/Form.jsx'
import { ConfirmDialog, Modal } from './ui/Modal.jsx'
import { Notice } from './ui/States.jsx'
import { useAction } from '../hooks/useAction.js'
import { filtersService } from '../services/filtersService.js'
import { errorMessage } from '../utils/errors.js'
import { fileName, missingFiles, PHOTO_SLOT, SLOTS } from '../utils/filterAssets.js'
import { formatBytes, isModelFilter, validateThumbnail } from '../utils/model3d.js'
import { validateImageFile } from '../utils/validation.js'

function Slot({ slot, filter, onUpdated }) {
  const [file, setFile] = useState(null)
  const [error, setError] = useState(null)
  const [removing, setRemoving] = useState(false)
  const { run, busy } = useAction()
  const path = filter[slot.pathKey]
  const photo = slot.kind === 'photo'
  // The backend refuses to clear an asset or thumbnail while the filter is live.
  const locked = slot.required && filter.is_active

  async function upload() {
    const problem = photo ? validateThumbnail(file) || (file ? null : 'Choose a picture first.') : slot.image ? validateImageFile(file, 'avatar') : file ? null : 'Choose a file first.'
    setError(problem)
    if (problem) return
    const send = () => (photo ? filtersService.setPreviewImage(filter, file) : filtersService.uploadFile(filter, slot.kind, file))
    const next = await run(send, `${slot.label} ${path ? 'replaced' : 'uploaded'}`, { onError: (e) => setError(errorMessage(e)) })
    if (next) {
      setFile(null)
      onUpdated(next)
    }
  }
  async function remove() {
    const next = await run(() => filtersService.clearFile(filter, slot.kind), `${slot.label} removed`)
    setRemoving(false)
    if (next) onUpdated(next)
  }

  return (
    <div className="card" style={{ boxShadow: 'none' }}>
      <div className="card__body stack" style={{ gap: 'var(--space-3)' }}>
        <div className="row">
          <strong>{slot.label}</strong>
          <Badge tone={path ? 'success' : slot.required ? 'warning' : 'neutral'}>{path ? 'Uploaded' : slot.required ? 'Missing' : 'Not set'}</Badge>
          {path && <code title={path}>{fileName(path)}</code>}
        </div>
        <Field label={path ? `Replace ${slot.label.toLowerCase()}` : `Upload ${slot.label.toLowerCase()}`} hint={slot.hint} error={error}>
          {(a11y) => <input className="input" type="file" accept={slot.image ? 'image/png,image/jpeg,image/webp' : undefined} onChange={(e) => (setFile(e.target.files?.[0] ?? null), setError(null))} {...a11y} />}
        </Field>
        <div className="row">
          <Button variant="primary" size="sm" onClick={upload} loading={busy} disabled={!file}>{path ? 'Replace' : 'Upload'}</Button>
          {path && !photo && <Button variant="danger" size="sm" onClick={() => setRemoving(true)} disabled={busy || locked} title={locked ? 'Disable the filter before removing this file' : undefined}>Remove</Button>}
        </div>
        {path && locked && !photo && <span className="muted">Disable the filter to remove this file. You can still replace it.</span>}
      </div>
      {removing && (
        <ConfirmDialog title={`Remove the ${slot.label.toLowerCase()}?`} confirmLabel="Remove" busy={busy} onCancel={() => setRemoving(false)} onConfirm={remove}>
          <p>The stored file <code>{fileName(path)}</code> will be permanently deleted.</p>
        </ConfirmDialog>
      )}
    </div>
  )
}

export default function FilterAssetManager({ filter: initial, onClose, onChanged }) {
  const [filter, setFilter] = useState(initial)
  const update = (next) => (setFilter(next), onChanged())
  const missing = missingFiles(filter)
  // A 3D model is replaced only by uploading a new .glb (it is analysed and fitted again); its file cannot be swapped here for
  // an arbitrary one, so the AR-asset slot is replaced by a read-only description. Thumbnail and preview stay editable.
  const model = isModelFilter(filter)
  // Its picture is ONE "Preview photo" (a realistic portrait, optimised to WebP by the backend): it becomes both the thumbnail and the
  // larger preview, and replacing it never touches the model.
  const slots = model ? [PHOTO_SLOT] : SLOTS
  return (
    <Modal title={`Files for ${filter.name}`} onClose={onClose} wide footer={<Button onClick={onClose}>Done</Button>}>
      <div className="stack">
        {filter.is_active ? <Notice>This filter is live. Replacing a file takes effect immediately; the old file is deleted.</Notice> : missing.filter((m) => !model || m !== 'AR asset').length > 0 ? <Notice tone="warning">Still needed before it can be enabled: {missing.filter((m) => m !== 'Preview').join(', ') || 'nothing (the preview is optional)'}.</Notice> : <Notice tone="success">All required files are uploaded. You can enable the filter from the list.</Notice>}
        {model && (
          <Notice>
            <strong>3D model</strong>: {fileName(filter.asset_path) ?? 'missing'} ({formatBytes(filter.model_bytes)}). To replace the model, upload
            a new .glb with <em>Upload 3D model</em>; it is analysed and aligned again. Only its preview photo can be changed here; the photo is a thumbnail, never the effect.
          </Notice>
        )}
        {slots.map((slot) => <Slot key={slot.kind} slot={slot} filter={filter} onUpdated={update} />)}
      </div>
    </Modal>
  )
}
