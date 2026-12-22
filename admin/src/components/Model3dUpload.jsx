import { useState } from 'react'

import { Badge } from './ui/Badge.jsx'
import Button from './ui/Button.jsx'
import { Field, SelectField, TextField } from './ui/Form.jsx'
import { ConfirmDialog, Modal } from './ui/Modal.jsx'
import { Notice } from './ui/States.jsx'
import { useToast } from './ui/toastContext.js'
import { useAction } from '../hooks/useAction.js'
import { filtersService } from '../services/filtersService.js'
import { errorMessage } from '../utils/errors.js'
import {
  canPublishModel,
  hasGlbMagic,
  MODEL_KIND_OPTIONS,
  modelKindLabel,
  modelSummary,
  publishBlockedReason,
  validateModelFile,
  validateThumbnail,
} from '../utils/model3d.js'

const STATUS_BADGE = {
  ok: { tone: 'success', label: 'Ready to publish' },
  needs_review: { tone: 'warning', label: 'Needs review' },
  invalid: { tone: 'danger', label: 'Not usable' },
  none: { tone: 'neutral', label: 'Not analysed' },
}

function Table({ rows }) {
  return (
    <table className="table" style={{ width: '100%' }}>
      <tbody>
        {rows.map(([label, value]) => (
          <tr key={label}>
            <th scope="row" style={{ textAlign: 'left', fontWeight: 500 }}>{label}</th>
            <td>{value}</td>
          </tr>
        ))}
      </tbody>
    </table>
  )
}

// Upload a .glb -> automatic validation, measurement and fitting -> preview -> Publish. The admin chooses a name and Hairstyles or
// Beards, and may replace the automatic thumbnail. There is nothing to align: the placement is derived from the model's geometry
// against the fitting template, and shown read-only.
export default function Model3dUpload({ onClose, onChanged }) {
  const toast = useToast()
  const { run, busy } = useAction()
  const [file, setFile] = useState(null)
  const [thumb, setThumb] = useState(null)
  const [kind, setKind] = useState('')
  const [name, setName] = useState('')
  const [error, setError] = useState(null)
  const [thumbError, setThumbError] = useState(null)
  const [result, setResult] = useState(null) // the analysed (inactive) filter
  const [discarding, setDiscarding] = useState(false)

  async function process() {
    let problem = validateModelFile(file, kind)
    if (!problem && !(await hasGlbMagic(file))) problem = 'This is not a GLB file (it does not start with "glTF").'
    const thumbProblem = validateThumbnail(thumb)
    setError(problem)
    setThumbError(thumbProblem)
    if (problem || thumbProblem) return
    let created = await run(() => filtersService.autoUpload3d(file, { name: name.trim() || undefined, kind }), null, {
      onError: (e) => setError(errorMessage(e)),
    })
    if (!created) return
    if (thumb) {
      // The automatic thumbnail is replaced by the chosen realistic portrait (optimised to WebP by the backend); a failure keeps the
      // automatic one and says so.
      const replaced = await run(() => filtersService.setPreviewImage(created, thumb))
      if (replaced) created = replaced
      else toast.info('The automatic thumbnail is kept.')
    }
    setResult(created)
    setName(created.name)
    onChanged()
  }

  async function publish() {
    const patched = name.trim() !== result.name ? await run(() => filtersService.update(result.id, { name: name.trim() })) : result
    if (!patched) return
    const live = await run(() => filtersService.enable(result.id), 'Filter published')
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
    if (result) toast.info('Saved as an inactive draft. Publish it from the list when you are ready.')
    onClose()
  }

  if (!result) {
    return (
      <Modal
        title="Upload 3D model"
        onClose={busy ? () => {} : onClose}
        footer={
          <>
            <Button onClick={onClose} disabled={busy}>Cancel</Button>
            <Button variant="primary" onClick={process} loading={busy} disabled={!file || !kind}>Upload and analyse</Button>
          </>
        }
      >
        <div className="stack">
          <Notice>
            Upload one hairstyle or beard as a binary glTF (.glb) built on the New Looks reference head. The system checks it, measures
            it against the fitting template and aligns it to the face automatically. There is no offset, rotation or scale to enter.
            This is for real 3D models only; use <strong>Upload filter</strong> for flat pictures.
          </Notice>
          <Field label="3D model (.glb)" hint="Binary glTF, up to 8 MB, embedded PNG/JPEG textures." error={error}>
            {(a11y) => (
              <input
                className="input"
                type="file"
                accept=".glb,model/gltf-binary"
                onChange={(e) => (setFile(e.target.files?.[0] ?? null), setError(null))}
                disabled={busy}
                {...a11y}
              />
            )}
          </Field>
          <SelectField label="Category" value={kind} onChange={setKind} options={MODEL_KIND_OPTIONS} placeholder="Choose..." disabled={busy} />
          <TextField label="Name (optional)" value={name} onChange={setName} maxLength={100} hint="Defaults to the file name." />
          <Field label="Preview photo (optional)" hint="A realistic portrait of a person with this look: PNG, JPEG or WebP up to 12 MB, optimised automatically. Shown in the camera, Explore and Home as a thumbnail only; the live effect is always the 3D model. Leave empty to draw a simple one." error={thumbError}>
            {(a11y) => (
              <input
                className="input"
                type="file"
                accept="image/png,image/jpeg,image/webp"
                onChange={(e) => (setThumb(e.target.files?.[0] ?? null), setThumbError(null))}
                disabled={busy}
                {...a11y}
              />
            )}
          </Field>
          {busy && <p className="muted" role="status">Checking and measuring the model...</p>}
        </div>
      </Modal>
    )
  }

  const summary = modelSummary(result)
  const badge = STATUS_BADGE[summary.status]
  const blocked = publishBlockedReason({ name, status: summary.status })
  return (
    <Modal
      title="Check and publish"
      wide
      onClose={busy ? () => {} : close}
      footer={
        <>
          <Button variant="danger" onClick={() => setDiscarding(true)} disabled={busy}>Discard</Button>
          <Button onClick={close} disabled={busy}>Keep as draft</Button>
          <Button variant="primary" onClick={publish} loading={busy} disabled={!canPublishModel({ name, status: summary.status })} title={blocked ?? undefined}>Publish</Button>
        </>
      }
    >
      <div className="stack">
        {summary.problems.map((p) => <Notice key={p} tone="danger">{p}</Notice>)}
        {summary.warnings.map((w) => <Notice key={w} tone="warning">{w}</Notice>)}
        {blocked && summary.status !== 'ok' && <Notice tone="warning">{blocked}</Notice>}
        <div className="row" style={{ alignItems: 'flex-start', gap: 'var(--space-4)', flexWrap: 'wrap' }}>
          <div className="stack" style={{ maxWidth: 340, width: '100%' }}>
            {result.preview_url ? (
              <img src={result.preview_url} alt={`Automatic preview of ${result.name}`} style={{ width: '100%', borderRadius: 12 }} />
            ) : (
              <p className="muted">No preview available.</p>
            )}
            <p className="muted">
              Automatic schematic preview (front and side, flat shaded on the reference head). It is a quick check of shape and
              position, not a photo-real render and not the phone's lighting.
            </p>
            {result.thumbnail_url && <img className="thumb" src={result.thumbnail_url} alt={`Thumbnail of ${result.name}`} />}
          </div>
          <div className="stack" style={{ flex: 1, minWidth: 240 }}>
            <TextField label="Name" value={name} onChange={setName} maxLength={100} />
            <p>
              <Badge tone={badge.tone}>{badge.label}</Badge> <Badge tone="info">3D model</Badge>{' '}
              <Badge tone="neutral">{modelKindLabel(result.kind)}</Badge>
            </p>
            <Table rows={summary.rows} />
            <strong>Placement (automatic, read-only)</strong>
            <Table rows={summary.fit} />
            <p className="muted">
              The placement was derived from the model's geometry against the fitting template. Real faces differ slightly, so the
              phone also adapts the width and chin to the tracked face. Publishing makes the model available to download in the app.
            </p>
          </div>
        </div>
      </div>
      {discarding && (
        <ConfirmDialog title="Discard this draft?" confirmLabel="Discard" busy={busy} onCancel={() => setDiscarding(false)} onConfirm={discard}>
          <p>The uploaded model, thumbnail and preview will be deleted. Nothing was published.</p>
        </ConfirmDialog>
      )}
    </Modal>
  )
}
