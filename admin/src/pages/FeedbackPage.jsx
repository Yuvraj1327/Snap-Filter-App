import { useEffect, useState } from 'react'

import { Badge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { SelectField, TextAreaField } from '../components/ui/Form.jsx'
import { ConfirmDialog, Modal } from '../components/ui/Modal.jsx'
import Pagination from '../components/ui/Pagination.jsx'
import { Skeleton } from '../components/ui/Skeleton.jsx'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { feedbackService } from '../services/feedbackService.js'
import { fieldErrors } from '../utils/errors.js'
import { formatDateTime, formatNumber, titleCase } from '../utils/format.js'
import { PAGE_SIZE, withFilter } from '../utils/query.js'
import { validateFeedbackNote } from '../utils/validation.js'

const STATUSES = [
  { value: 'open', label: 'Open', tone: 'warning' },
  { value: 'in_progress', label: 'In progress', tone: 'info' },
  { value: 'resolved', label: 'Resolved', tone: 'success' },
  { value: 'closed', label: 'Closed', tone: 'neutral' },
]
const TYPES = ['feedback', 'bug', 'suggestion', 'support', 'other']
const statusOf = (value) => STATUSES.find((s) => s.value === value) ?? { label: titleCase(value), tone: 'neutral' }
const StatusBadge = ({ status }) => <Badge tone={statusOf(status).tone}>{statusOf(status).label}</Badge>
// Shows a placeholder, never a made-up number, until the backend has answered.
const Count = ({ value }) => (value === undefined ? <Skeleton width="40%" height={28} /> : <div className="stat__value">{formatNumber(value)}</div>)
const sender = (f) => f.user_name || f.user_email || 'Deleted user'

function Detail({ item, onClose, onSaved }) {
  const [status, setStatus] = useState(item.status)
  const [note, setNote] = useState(item.admin_note ?? '')
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const changed = status !== item.status || note.trim() !== (item.admin_note ?? '')

  async function save(event) {
    event.preventDefault()
    const problems = validateFeedbackNote({ admin_note: note })
    setErrors(problems)
    if (Object.keys(problems).length) return
    const saved = await run(() => feedbackService.update(item.id, { status, admin_note: note.trim() }), 'Saved', { onError: (e) => setErrors(fieldErrors(e)) })
    if (saved) onSaved()
  }

  return (
    <Modal title={item.subject || `${titleCase(item.type)} from ${sender(item)}`} onClose={onClose} wide>
      <form className="form" onSubmit={save} noValidate>
        <dl className="dl">
          <dt className="muted">From</dt>
          <dd>{sender(item)}{item.user_name && item.user_email ? <span className="muted"> · {item.user_email}</span> : null}</dd>
          <dt className="muted">Type</dt>
          <dd>{titleCase(item.type)}</dd>
          <dt className="muted">Received</dt>
          <dd>{formatDateTime(item.created_at)}</dd>
          <dt className="muted">App</dt>
          <dd>{[item.platform && titleCase(item.platform), item.app_version && `v${item.app_version}`].filter(Boolean).join(' · ') || '—'}</dd>
          {item.resolved_at && (<><dt className="muted">Resolved</dt><dd>{formatDateTime(item.resolved_at)}</dd></>)}
        </dl>
        <div className="card" style={{ boxShadow: 'none' }}>
          <div className="card__body pre-wrap">{item.message}</div>
        </div>
        <SelectField label="Status" value={status} onChange={setStatus} options={STATUSES.map((s) => ({ value: s.value, label: s.label }))} />
        <TextAreaField label="Internal note" hint="Only admins see this. Customers are not emailed from here." value={note} onChange={setNote} error={errors.admin_note} maxLength={2000} />
        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>Close</Button>
          <Button type="submit" variant="primary" loading={busy} disabled={!changed}>Save</Button>
        </div>
      </form>
    </Modal>
  )
}

export default function FeedbackPage() {
  const [state, setState] = useState({ page: 1, status: '', type: '', q: '' })
  const [search, setSearch] = useState('')
  const [viewing, setViewing] = useState(null)
  const [deleting, setDeleting] = useState(null)
  const { run, busy } = useAction()

  useEffect(() => {
    const t = setTimeout(() => setState((s) => (s.q === search.trim() ? s : { ...s, q: search.trim(), page: 1 })), 300)
    return () => clearTimeout(t)
  }, [search])

  const summary = useResource((signal) => feedbackService.summary({ signal }), [])
  const { data, error, loading, reload } = useResource(
    (signal) => feedbackService.list({ page: state.page, page_size: PAGE_SIZE, status: state.status, type: state.type, q: state.q }, { signal }),
    [state.page, state.status, state.type, state.q],
  )
  const refresh = () => (reload(), summary.reload())

  async function confirmDelete() {
    const done = await run(() => feedbackService.remove(deleting.id), 'Feedback deleted')
    if (done !== undefined) {
      setDeleting(null)
      refresh()
    }
  }

  return (
    <div className="stack">
      <PageHeader title="Feedback & Support" description="Messages customers send from the app." />
      <div className="grid grid--stats">
        <button type="button" className="card stat stat--button" aria-pressed={state.status === ''} onClick={() => setState(withFilter(state, 'status', ''))}>
          <div className="stat__label">All</div>
          <Count value={summary.data?.total} />
        </button>
        {STATUSES.map((s) => (
          <button key={s.value} type="button" className="card stat stat--button" aria-pressed={state.status === s.value} onClick={() => setState(withFilter(state, 'status', s.value))}>
            <div className="stat__label">{s.label}</div>
            <Count value={summary.data?.[s.value]} />
          </button>
        ))}
      </div>
      <Card flush>
        <div className="toolbar">
          <input className="input" type="search" placeholder="Search message, subject or email" aria-label="Search feedback" value={search} onChange={(e) => setSearch(e.target.value)} maxLength={100} />
          <select className="select" aria-label="Filter by type" value={state.type} onChange={(e) => setState(withFilter(state, 'type', e.target.value))}>
            <option value="">All types</option>
            {TYPES.map((t) => <option key={t} value={t}>{titleCase(t)}</option>)}
          </select>
        </div>
        <DataTable
          caption="Feedback and support requests"
          rows={data?.items}
          loading={loading}
          error={error}
          onRetry={reload}
          emptyTitle={state.q || state.status || state.type ? 'Nothing matches' : 'No feedback yet'}
          emptyText={state.q || state.status || state.type ? 'Try clearing the filters.' : 'Messages sent from the app will appear here.'}
          columns={[
            { key: 'from', header: 'From', render: (f) => <strong>{sender(f)}</strong> },
            { key: 'type', header: 'Type', render: (f) => titleCase(f.type) },
            { key: 'message', header: 'Message', render: (f) => <span title={f.message}>{(f.subject ? `${f.subject}: ` : '') + (f.message.length > 80 ? `${f.message.slice(0, 80)}…` : f.message)}</span> },
            { key: 'status', header: 'Status', render: (f) => <StatusBadge status={f.status} /> },
            { key: 'created_at', header: 'Received', render: (f) => formatDateTime(f.created_at) },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (f) => (
              <div className="actions">
                <Button size="sm" onClick={() => setViewing(f)}>Open</Button>
                <Button size="sm" variant="danger" onClick={() => setDeleting(f)}>Delete</Button>
              </div>
            ) },
          ]}
        />
        {data && <Pagination page={state.page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={(page) => setState({ ...state, page })} />}
      </Card>
      {viewing && <Detail item={viewing} onClose={() => setViewing(null)} onSaved={() => (setViewing(null), refresh())} />}
      {deleting && (
        <ConfirmDialog title="Delete this feedback?" busy={busy} onCancel={() => setDeleting(null)} onConfirm={confirmDelete}>
          <p>The message from <strong>{sender(deleting)}</strong> and your internal note will be permanently deleted.</p>
        </ConfirmDialog>
      )}
    </div>
  )
}
