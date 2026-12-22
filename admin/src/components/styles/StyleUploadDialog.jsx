import { useState } from 'react'

import { Badge } from '../ui/Badge.jsx'
import Button from '../ui/Button.jsx'
import { Field, SelectField, TextField } from '../ui/Form.jsx'
import { ConfirmDialog, Modal } from '../ui/Modal.jsx'
import { Notice } from '../ui/States.jsx'
import { useToast } from '../ui/toastContext.js'
import { useAction } from '../../hooks/useAction.js'
import { errorMessage } from '../../utils/errors.js'
import { hasGlbMagic, modelSummary } from '../../utils/model3d.js'
import { BEARD_STYLE_OPTIONS, beardStyleLabel, publishCheck, validateStyleUpload } from '../../utils/styles.js'
import DetailTable from './DetailTable.jsx'
import PhotoControl from './PhotoControl.jsx'

const STATUS_BADGE = {
  ok: { tone: 'success', label: 'Ready to publish' },
  needs_review: { tone: 'warning', label: 'Needs review' },
  invalid: { tone: 'danger', label: 'Not usable' },
  none: { tone: 'neutral', label: 'Not analysed' },
}

// Upload a .glb (and optionally a realistic preview photo) -> automatic check -> look at it -> Publish or keep as a draft.
// The record is created by the backend as an INACTIVE draft, and only if the same name or the same file does not exist already.
export default function StyleUploadDialog({ section, service, onClose, onChanged }) {
  const toast = useToast()
  const { run, busy } = useAction()
  const isBeard = section.kind === 'beard'
  const [file, setFile] = useState(null)
  const [photo, setPhoto] = useState(null)
  const [name, setName] = useState('')
  const [style, setStyle] = useState('beard')
  const [errors, setErrors] = useState({})
  const [serverError, setServerError] = useState(null)
  const [result, setResult] = useState(null) // the analysed (inactive) item
  const [discarding, setDiscarding] = useState(false)

  async function submit() {
    const problems = validateStyleUpload({ file, photo, kind: section.kind, style })
    if (!problems.file && !(await hasGlbMagic(file))) problems.file = 'This is not a GLB file (it does not start with "glTF").'
    setErrors(problems)
    setServerError(null)
    if (Object.keys(problems).length) return
    let created = await run(() => service.upload(file, { name: name.trim() || undefined, style: isBeard ? style : undefined }), null, { onError: (e) => setServerError(errorMessage(e)) })
    if (!created) return
    onChanged()
    if (photo) {
      const withPhoto = await run(async () => {
        await service.setPhoto(created, photo)
        return service.get(created.id)
      })
      if (withPhoto) created = withPhoto
      else toast.info('The automatic thumbnail is kept. You can add the photo from the list.')
    }
    setResult(created)
    setName(created.name)
  }

  async function publish() {
    let current = result
    if (name.trim() !== result.name) {
      current = await run(() => service.update(result.id, { name: name.trim() }))
      if (!current) return
    }
    const live = await run(() => service.publish(current.id), `${section.title} published`)
    if (live) {
      onChanged()
      onClose()
    }
  }

  async function discard() {
    const done = await run(() => service.remove(result), 'Draft discarded')
    setDiscarding(false)
    if (done !== undefined) {
      onChanged()
      setResult(null)
      setFile(null)
      setPhoto(null)
    }
  }

  function keepDraft() {
    toast.info('Saved as a draft. Publish it from the list when you are ready.')
    onClose()
  }

  if (!result) {
    return (
      <Modal
        title={section.uploadLabel}
        onClose={busy ? () => {} : onClose}
        footer={
          <>
            <Button onClick={onClose} disabled={busy}>Cancel</Button>
            <Button variant="primary" onClick={submit} loading={busy} disabled={!file}>Upload and check</Button>
          </>
        }
      >
        <div className="stack">
          <Notice>
            Upload one {section.singular} as a binary glTF (.glb) built on the New Looks reference head. The system checks it and aligns it to the face
            automatically; there is nothing to position by hand. It is saved as a <strong>draft</strong>: nothing reaches customers until you publish it.
          </Notice>
          {serverError && <Notice tone="danger">{serverError}</Notice>}
          <Field label="3D model (.glb)" hint="Binary glTF, up to 8 MB, embedded PNG/JPEG textures." error={errors.file}>
            {(a11y) => <input className="input" type="file" accept=".glb,model/gltf-binary" onChange={(e) => (setFile(e.target.files?.[0] ?? null), setErrors((x) => ({ ...x, file: undefined })), setServerError(null))} disabled={busy} {...a11y} />}
          </Field>
          {isBeard && <SelectField label="Category" value={style} onChange={setStyle} options={BEARD_STYLE_OPTIONS} error={errors.style} disabled={busy} hint="Beards and moustaches are counted separately." />}
          <TextField label="Name (optional)" value={name} onChange={(v) => (setName(v), setServerError(null))} maxLength={100} hint="Defaults to the file name. A name that already exists is refused." disabled={busy} />
          <Field label="Realistic preview photo (recommended)" hint="A realistic portrait of a person with this look: PNG, JPEG or WebP up to 12 MB. Shown to customers as the thumbnail; the live effect is always the 3D model. Without one, a simple drawing is used." error={errors.photo}>
            {(a11y) => <input className="input" type="file" accept="image/png,image/jpeg,image/webp" onChange={(e) => (setPhoto(e.target.files?.[0] ?? null), setErrors((x) => ({ ...x, photo: undefined })))} disabled={busy} {...a11y} />}
          </Field>
          {busy && <p className="muted" role="status">Checking and measuring the model...</p>}
        </div>
      </Modal>
    )
  }

  const summary = modelSummary(result)
  const badge = STATUS_BADGE[summary.status]
  const check = publishCheck({ ...result, name })
  return (
    <Modal
      title="Check and publish"
      wide
      onClose={busy ? () => {} : keepDraft}
      footer={
        <>
          <Button variant="danger" onClick={() => setDiscarding(true)} disabled={busy}>Discard</Button>
          <Button onClick={keepDraft} disabled={busy}>Keep as draft</Button>
          <Button variant="primary" onClick={publish} loading={busy} disabled={!check.ok} title={check.reason ?? undefined}>Publish</Button>
        </>
      }
    >
      <div className="stack">
        {summary.problems.map((p) => <Notice key={p} tone="danger">{p}</Notice>)}
        {summary.warnings.map((w) => <Notice key={w} tone="warning">{w}</Notice>)}
        {check.reason && summary.status === 'ok' && <Notice tone="warning">{check.reason}</Notice>}
        {check.ok && check.warnings.map((w) => <Notice key={w} tone="warning">{w}</Notice>)}
        <div className="style-preview">
          <div className="stack">
            {result.preview_url ? <img className="portrait" src={result.preview_url} alt={`Preview of ${result.name}`} /> : <p className="muted">No preview available.</p>}
            <p className="muted">
              {result.has_human_photo ? 'This is the realistic preview photo customers will see.' : 'Automatic schematic preview (front and side, flat shaded on the reference head). A quick check of shape and position, not a photo.'}
            </p>
            <PhotoControl item={result} service={service} onChanged={setResult} />
          </div>
          <div className="stack">
            <TextField label="Name" value={name} onChange={setName} maxLength={100} />
            <p>
              <Badge tone={badge.tone}>{badge.label}</Badge> <Badge tone="info">3D model</Badge>{' '}
              <Badge tone="neutral">{isBeard ? beardStyleLabel(result.style) : 'Hairstyle'}</Badge>
            </p>
            <DetailTable rows={summary.rows} />
            <p className="muted">Placement was derived from the model's geometry against the fitting template. Publishing makes it available in the app.</p>
          </div>
        </div>
      </div>
      {discarding && (
        <ConfirmDialog title="Discard this draft?" confirmLabel="Discard" busy={busy} onCancel={() => setDiscarding(false)} onConfirm={discard}>
          <p>The uploaded model, thumbnail and preview of <strong>{result.name}</strong> will be deleted. Nothing was published.</p>
        </ConfirmDialog>
      )}
    </Modal>
  )
}
