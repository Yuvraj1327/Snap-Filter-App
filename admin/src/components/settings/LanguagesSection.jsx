import { useState } from 'react'

import { ActiveBadge, Badge } from '../ui/Badge.jsx'
import Button from '../ui/Button.jsx'
import { Card } from '../ui/Card.jsx'
import DataTable from '../ui/DataTable.jsx'
import { TextField } from '../ui/Form.jsx'
import { ConfirmDialog, Modal } from '../ui/Modal.jsx'
import { Notice } from '../ui/States.jsx'
import { useAction } from '../../hooks/useAction.js'
import { useResource } from '../../hooks/useResource.js'
import { appConfigService } from '../../services/appConfigService.js'
import { fieldErrors } from '../../utils/errors.js'
import { formatNumber } from '../../utils/format.js'
import { validateLanguage } from '../../utils/validation.js'

function LanguageForm({ language, onClose, onSaved }) {
  const isNew = !language
  const [values, setValues] = useState({
    code: language?.code ?? '',
    name: language?.name ?? '',
    native_name: language?.native_name ?? '',
    sort_order: String(language?.sort_order ?? 0),
  })
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateLanguage(values, { isNew })
    setErrors(problems)
    if (Object.keys(problems).length) return
    const body = { name: values.name.trim(), native_name: values.native_name.trim() || null, sort_order: Number(values.sort_order) }
    const saved = await run(
      () => (isNew ? appConfigService.createLanguage({ ...body, code: values.code.trim() }) : appConfigService.updateLanguage(language.code, body)),
      isNew ? 'Language added' : 'Language saved',
      { onError: (e) => setErrors(fieldErrors(e)) },
    )
    if (saved) onSaved()
  }

  return (
    <Modal title={isNew ? 'Add language' : `Edit ${language.name}`} onClose={onClose}>
      <form className="form" onSubmit={submit} noValidate>
        <TextField label="Language code" value={values.code} onChange={set('code')} error={errors.code} disabled={!isNew} hint="Short code such as en, hi, es or pt-BR. It cannot be changed later." maxLength={12} />
        <TextField label="Name" value={values.name} onChange={set('name')} error={errors.name} maxLength={100} placeholder="Hindi" />
        <TextField label="Native name (optional)" value={values.native_name} onChange={set('native_name')} error={errors.native_name} maxLength={100} placeholder="हिन्दी" />
        <TextField label="Sort order" type="number" value={values.sort_order} onChange={set('sort_order')} error={errors.sort_order} hint="Lower numbers appear first in the app's language list." />
        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>Cancel</Button>
          <Button type="submit" variant="primary" loading={busy}>Save</Button>
        </div>
      </form>
    </Modal>
  )
}

export default function LanguagesSection() {
  const { data, error, loading, reload } = useResource((signal) => appConfigService.listLanguages({ signal }), [])
  const [editing, setEditing] = useState(null) // null | 'new' | language
  const [deleting, setDeleting] = useState(null)
  const { run, busy } = useAction()

  async function toggle(language) {
    const done = await run(() => appConfigService.updateLanguage(language.code, { is_active: !language.is_active }), language.is_active ? 'Language disabled' : 'Language enabled')
    if (done) reload()
  }
  async function makeDefault(language) {
    const done = await run(() => appConfigService.makeDefaultLanguage(language.code), `${language.name} is now the default`)
    if (done) reload()
  }
  async function confirmDelete() {
    const done = await run(() => appConfigService.removeLanguage(deleting.code), 'Language removed')
    if (done !== undefined) {
      setDeleting(null)
      reload()
    }
  }

  return (
    <Card title="Languages" actions={<Button variant="primary" size="sm" onClick={() => setEditing('new')}>Add language</Button>} flush>
      <div style={{ padding: 'var(--space-4) var(--space-5)' }}>
        <Notice>These are the languages the app offers in its language picker. The default is used when a customer has not chosen one. Translations themselves ship inside the app.</Notice>
      </div>
      <DataTable
        caption="App languages"
        rows={data}
        loading={loading}
        error={error}
        onRetry={reload}
        rowKey={(l) => l.code}
        emptyTitle="No languages"
        columns={[
          { key: 'name', header: 'Language', render: (l) => <><strong>{l.name}</strong>{l.native_name && l.native_name !== l.name ? <span className="muted"> · {l.native_name}</span> : null}</> },
          { key: 'code', header: 'Code', render: (l) => <code>{l.code}</code> },
          { key: 'users', header: 'Users', align: 'num', render: (l) => formatNumber(l.users) },
          { key: 'status', header: 'Status', render: (l) => <div className="row" style={{ gap: 4 }}><ActiveBadge active={l.is_active} />{l.is_default && <Badge tone="info">Default</Badge>}</div> },
          {
            key: 'actions',
            header: <span className="sr-only">Actions</span>,
            render: (l) => (
              <div className="actions">
                <Button size="sm" onClick={() => setEditing(l)}>Edit</Button>
                {!l.is_default && l.is_active && <Button size="sm" onClick={() => makeDefault(l)} disabled={busy}>Make default</Button>}
                {!l.is_default && <Button size="sm" onClick={() => toggle(l)} disabled={busy}>{l.is_active ? 'Disable' : 'Enable'}</Button>}
                {!l.is_default && <Button size="sm" variant="danger" onClick={() => setDeleting(l)}>Delete</Button>}
              </div>
            ),
          },
        ]}
      />
      {editing && <LanguageForm language={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={() => (setEditing(null), reload())} />}
      {deleting && (
        <ConfirmDialog title="Remove this language?" confirmLabel="Remove" busy={busy} onCancel={() => setDeleting(null)} onConfirm={confirmDelete}>
          <p>
            <strong>{deleting.name}</strong> will no longer be offered in the app.
            {deleting.users > 0 && ` ${formatNumber(deleting.users)} user(s) currently prefer it; their saved choice is kept but they will not see it in the picker.`}
          </p>
        </ConfirmDialog>
      )}
    </Card>
  )
}
