import { useState } from 'react'

import Button from '../ui/Button.jsx'
import { Field } from '../ui/Form.jsx'
import { useAction } from '../../hooks/useAction.js'
import { errorMessage } from '../../utils/errors.js'
import { validateThumbnail } from '../../utils/model3d.js'

// Replaces the realistic human preview photo of an existing item. Only the thumbnail and the preview change: the 3D model and
// whether the item is published are untouched (backend: PUT /admin/filters/{id}/preview-image).
export default function PhotoControl({ item, service, onChanged }) {
  const { run, busy } = useAction()
  const [file, setFile] = useState(null)
  const [error, setError] = useState(null)

  async function upload() {
    const problem = validateThumbnail(file) || (file ? null : 'Choose a picture first.')
    setError(problem)
    if (problem) return
    const saved = await run(
      async () => {
        await service.setPhoto(item, file)
        return service.get(item.id)
      },
      item.has_human_photo ? 'Preview photo replaced' : 'Preview photo added',
      { onError: (e) => setError(errorMessage(e)) },
    )
    if (saved) {
      setFile(null)
      onChanged(saved)
    }
  }

  return (
    <div className="stack" style={{ gap: 'var(--space-2)' }}>
      <Field label={item.has_human_photo ? 'Replace preview photo' : 'Add a realistic preview photo'} hint="A realistic portrait of a person with this look: PNG, JPEG or WebP up to 12 MB, cropped to a square and optimised automatically. It is only the thumbnail; the live effect stays the 3D model." error={error}>
        {(a11y) => <input className="input" type="file" accept="image/png,image/jpeg,image/webp" onChange={(e) => (setFile(e.target.files?.[0] ?? null), setError(null))} disabled={busy} {...a11y} />}
      </Field>
      <div>
        <Button size="sm" variant="primary" onClick={upload} loading={busy} disabled={!file}>{item.has_human_photo ? 'Replace photo' : 'Upload photo'}</Button>
      </div>
    </div>
  )
}
