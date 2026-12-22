import { useState } from 'react'

import Button from '../ui/Button.jsx'
import { SelectField, TextAreaField, TextField } from '../ui/Form.jsx'
import { Modal } from '../ui/Modal.jsx'
import { Notice } from '../ui/States.jsx'
import { useAction } from '../../hooks/useAction.js'
import { errorMessage, fieldErrors } from '../../utils/errors.js'
import { BEARD_STYLE_OPTIONS, validateStyleEdit } from '../../utils/styles.js'
import PhotoControl from './PhotoControl.jsx'

// Edit the details of an item. Its 3D model is never changed here (upload a new one instead); the realistic preview photo can be
// replaced. Renaming into a name that already exists is refused by the backend.
export default function StyleEditDialog({ item: initial, section, service, onClose, onChanged }) {
  const { run, busy } = useAction()
  const [item, setItem] = useState(initial)
  const [values, setValues] = useState({ name: initial.name, description: initial.description ?? '', sort_order: String(initial.sort_order ?? 0), style: initial.style ?? 'beard' })
  const [errors, setErrors] = useState({})
  const [failure, setFailure] = useState(null)
  const isBeard = section.kind === 'beard'
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateStyleEdit(values)
    setErrors(problems)
    setFailure(null)
    if (Object.keys(problems).length) return
    const body = { name: values.name.trim(), description: values.description.trim() || null, sort_order: Number(values.sort_order), ...(isBeard && { style: values.style }) }
    const saved = await run(() => service.update(item.id, body), 'Details saved', {
      onError: (error) => {
        const fields = fieldErrors(error)
        setErrors(fields)
        if (Object.keys(fields).length === 0) setFailure(errorMessage(error))
      },
    })
    if (saved) {
      onChanged()
      onClose()
    }
  }

  return (
    <Modal title={`Edit ${section.singular}`} wide onClose={busy ? () => {} : onClose}>
      <form className="form" onSubmit={submit} noValidate>
        {failure && <Notice tone="danger">{failure}</Notice>}
        <div className="form__grid">
          <TextField label="Name" value={values.name} onChange={set('name')} error={errors.name} maxLength={100} />
          {isBeard && <SelectField label="Category" value={values.style} onChange={set('style')} options={BEARD_STYLE_OPTIONS} error={errors.style} />}
        </div>
        <TextAreaField label="Description" value={values.description} onChange={set('description')} error={errors.description} />
        <TextField label="Sort order" type="number" value={values.sort_order} onChange={set('sort_order')} error={errors.sort_order} hint="Lower numbers appear first." />
        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>Cancel</Button>
          <Button type="submit" variant="primary" loading={busy}>Save</Button>
        </div>
      </form>
      <hr className="divider" />
      <PhotoControl item={item} service={service} onChanged={(next) => (setItem(next), onChanged())} />
    </Modal>
  )
}
