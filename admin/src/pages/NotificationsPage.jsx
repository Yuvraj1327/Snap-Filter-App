import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'

import { Badge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { Field, TextAreaField, TextField } from '../components/ui/Form.jsx'
import { Modal } from '../components/ui/Modal.jsx'
import Pagination from '../components/ui/Pagination.jsx'
import { Notice } from '../components/ui/States.jsx'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { notificationsService } from '../services/notificationsService.js'
import { errorMessage, fieldErrors, isApiError } from '../utils/errors.js'
import { formatDateTime, formatNumber } from '../utils/format.js'
import { PAGE_SIZE } from '../utils/query.js'
import { parseUserIds, validateNotification } from '../utils/validation.js'

function ComposeForm({ onClose, onCreated }) {
  const [values, setValues] = useState({ title: '', body: '' })
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateNotification(values)
    setErrors(problems)
    if (Object.keys(problems).length) return
    const created = await run(() => notificationsService.create({ title: values.title.trim(), body: values.body.trim() }), 'Notification saved as a draft', {
      onError: (e) => setErrors(fieldErrors(e)),
    })
    if (created) onCreated()
  }

  return (
    <Modal title="New notification" onClose={onClose}>
      <form className="form" onSubmit={submit} noValidate>
        <TextField label="Title" value={values.title} onChange={set('title')} error={errors.title} maxLength={200} />
        <TextAreaField label="Message" value={values.body} onChange={set('body')} error={errors.body} maxLength={2000} hint={`${values.body.length}/2000`} />
        <p className="muted">Saving creates a draft. Nothing is sent until you choose Send and confirm the audience.</p>
        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>Cancel</Button>
          <Button type="submit" variant="primary" loading={busy}>Save draft</Button>
        </div>
      </form>
    </Modal>
  )
}

function SendDialog({ notification, onClose, onSent }) {
  const [audience, setAudience] = useState('all')
  const [idsText, setIdsText] = useState('')
  const [problem, setProblem] = useState(null)
  const [result, setResult] = useState(null)
  const [busy, setBusy] = useState(false)

  async function send() {
    setProblem(null)
    let payload = { type: 'all' }
    if (audience === 'users') {
      const { ids, invalid } = parseUserIds(idsText)
      if (ids.length === 0) return setProblem('Enter at least one user ID.')
      if (invalid.length) return setProblem(`Not valid user IDs: ${invalid.join(', ')}`)
      payload = { type: 'users', user_ids: ids }
    }
    setBusy(true)
    try {
      setResult(await notificationsService.send(notification.id, payload))
      onSent()
    } catch (error) {
      // 503 push_provider_not_configured: nothing was sent and nothing changed.
      setProblem(isApiError(error) && error.code === 'invalid_recipients' ? `${error.message} ${(error.details?.user_ids ?? []).join(', ')}` : errorMessage(error))
    } finally {
      setBusy(false)
    }
  }

  if (result) {
    return (
      <Modal title="Send result" onClose={onClose} footer={<Button onClick={onClose}>Close</Button>}>
        <Notice tone={result.failed > 0 ? 'warning' : 'success'}>
          {formatNumber(result.recipients)} recipient(s): {formatNumber(result.sent)} accepted by the push provider, {formatNumber(result.failed)} failed.
        </Notice>
        <p className="muted" style={{ marginTop: 12 }}>
          "Accepted" means the provider took the message for delivery; it does not confirm the device received it. Delivery counts update in the history table.
        </p>
      </Modal>
    )
  }

  return (
    <Modal
      title={`Send “${notification.title}”`}
      onClose={busy ? () => {} : onClose}
      footer={
        <>
          <Button onClick={onClose} disabled={busy}>Cancel</Button>
          <Button variant="primary" onClick={send} loading={busy}>Send now</Button>
        </>
      }
    >
      <div className="form">
        {problem && <Notice tone="danger">{problem}</Notice>}
        <Field label="Audience">
          {(a11y) => (
            <select className="select" value={audience} onChange={(e) => setAudience(e.target.value)} {...a11y}>
              <option value="all">All active users</option>
              <option value="users">Specific users</option>
            </select>
          )}
        </Field>
        {audience === 'users' && <TextAreaField label="User IDs" value={idsText} onChange={setIdsText} hint="One per line, or separated by commas. Copy them from the Users page." />}
        <p className="muted">A notification can only be sent once.</p>
      </div>
    </Modal>
  )
}

export default function NotificationsPage() {
  const [page, setPage] = useState(1)
  const [params, setParams] = useSearchParams()
  const [composing, setComposing] = useState(params.get('new') === '1') // ?new=1 comes from Quick Actions
  useEffect(() => {
    if (params.get('new') === '1') setParams({}, { replace: true })
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  const [sending, setSending] = useState(null)
  const { data, error, loading, reload } = useResource((signal) => notificationsService.list({ page, page_size: PAGE_SIZE }, { signal }), [page])

  return (
    <>
      <PageHeader title="Notifications" description="Compose push notifications, send them, and review delivery." actions={<Button variant="primary" onClick={() => setComposing(true)}>New notification</Button>} />
      <Card title="History" flush>
        <DataTable
          caption="Notification history"
          rows={data?.items}
          loading={loading}
          error={error}
          onRetry={reload}
          emptyTitle="No notifications yet"
          emptyText="Compose your first notification."
          columns={[
            { key: 'title', header: 'Notification', render: (n) => (<><strong>{n.title}</strong><div className="muted" style={{ maxWidth: 360, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{n.body}</div></>) },
            { key: 'state', header: 'State', render: (n) => (n.sent_at ? <Badge tone="info">Sent {formatDateTime(n.sent_at)}</Badge> : <Badge>Draft</Badge>) },
            { key: 'recipients', header: 'Recipients', align: 'num', render: (n) => (n.sent_at ? formatNumber(n.deliveries.recipients) : '—') },
            { key: 'sent', header: 'Accepted by provider', align: 'num', render: (n) => (n.sent_at ? formatNumber(n.deliveries.sent) : '—') },
            { key: 'failed', header: 'Failed', align: 'num', render: (n) => (n.sent_at ? formatNumber(n.deliveries.failed) : '—') },
            { key: 'read', header: 'Read in app', align: 'num', render: (n) => (n.sent_at ? formatNumber(n.deliveries.read) : '—') },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (n) => <div className="actions">{!n.sent_at && <Button size="sm" variant="primary" onClick={() => setSending(n)}>Send</Button>}</div> },
          ]}
        />
        {data && <Pagination page={page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={setPage} />}
      </Card>
      <p className="muted" style={{ marginTop: 12 }}>
        “Accepted by provider” is what the push provider reported when the message was handed over. The panel never shows a message as delivered to a device; only “Read in app” is confirmed by the app itself.
      </p>
      {composing && <ComposeForm onClose={() => setComposing(false)} onCreated={() => (setComposing(false), reload())} />}
      {sending && <SendDialog notification={sending} onClose={() => setSending(null)} onSent={reload} />}
    </>
  )
}
