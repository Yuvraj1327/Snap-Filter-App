import { useState } from 'react'
import { useSearchParams } from 'react-router-dom'

import { SourceBadge, SubscriptionStatusBadge } from '../components/StatusBadges.jsx'
import { ActiveBadge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { Field, SelectField, TextAreaField, TextField } from '../components/ui/Form.jsx'
import { ConfirmDialog, Modal } from '../components/ui/Modal.jsx'
import Pagination from '../components/ui/Pagination.jsx'
import { Notice } from '../components/ui/States.jsx'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { plansService } from '../services/plansService.js'
import { subscriptionsService } from '../services/subscriptionsService.js'
import { fieldErrors } from '../utils/errors.js'
import { formatDate, formatDateTime, formatDuration, formatPrice } from '../utils/format.js'
import { PAGE_SIZE, withFilter } from '../utils/query.js'
import { validateGrant, validatePlan } from '../utils/validation.js'

// ----------------------------------------------------------------- plans
function PlanForm({ plan, onClose, onSaved }) {
  const [values, setValues] = useState({
    name: plan?.name ?? '',
    description: plan?.description ?? '',
    price_amount: String(plan?.price_amount ?? ''),
    currency_code: plan?.currency_code ?? 'INR',
    duration_days: String(plan?.duration_days ?? ''),
    android_product_id: plan?.android_product_id ?? '',
    ios_product_id: plan?.ios_product_id ?? '',
    sort_order: String(plan?.sort_order ?? 0),
  })
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validatePlan(values)
    setErrors(problems)
    if (Object.keys(problems).length) return
    const body = {
      name: values.name.trim(),
      description: values.description.trim() || null,
      price_amount: Number(values.price_amount),
      currency_code: values.currency_code,
      duration_days: Number(values.duration_days),
      android_product_id: values.android_product_id.trim() || null,
      ios_product_id: values.ios_product_id.trim() || null,
      sort_order: Number(values.sort_order),
    }
    const saved = await run(() => (plan ? plansService.update(plan.id, body) : plansService.create(body)), plan ? 'Plan saved' : 'Plan created', {
      onError: (error) => setErrors(fieldErrors(error)),
    })
    if (saved) onSaved()
  }

  return (
    <Modal title={plan ? 'Edit plan' : 'Add plan'} wide onClose={onClose}>
      <form className="form" onSubmit={submit} noValidate>
        <div className="form__grid">
          <TextField label="Name" value={values.name} onChange={set('name')} error={errors.name} maxLength={100} />
          <TextField label="Duration (days)" type="number" value={values.duration_days} onChange={set('duration_days')} error={errors.duration_days} hint="30 = monthly, 365 = yearly" />
          <TextField label="Price" type="number" value={values.price_amount} onChange={set('price_amount')} error={errors.price_amount} hint="Whole units of the currency." />
          <TextField label="Currency" value={values.currency_code} onChange={(v) => set('currency_code')(v.toUpperCase())} error={errors.currency_code} maxLength={3} />
          <TextField label="Google Play product ID" value={values.android_product_id} onChange={set('android_product_id')} error={errors.android_product_id} hint="Must match the product in Play Console." />
          <TextField label="App Store product ID" value={values.ios_product_id} onChange={set('ios_product_id')} error={errors.ios_product_id} hint="Must match the product in App Store Connect." />
        </div>
        <TextAreaField label="Description" value={values.description} onChange={set('description')} error={errors.description} />
        <TextField label="Sort order" type="number" value={values.sort_order} onChange={set('sort_order')} error={errors.sort_order} />
        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>Cancel</Button>
          <Button type="submit" variant="primary" loading={busy}>Save</Button>
        </div>
      </form>
    </Modal>
  )
}

function PlansTab() {
  const [page, setPage] = useState(1)
  const [editing, setEditing] = useState(null)
  const { run, busy } = useAction()
  const { data, error, loading, reload } = useResource((signal) => plansService.list({ page, page_size: PAGE_SIZE }, { signal }), [page])

  async function toggle(plan) {
    const done = await run(() => (plan.is_active ? plansService.disable(plan.id) : plansService.enable(plan.id)), plan.is_active ? 'Plan disabled' : 'Plan enabled')
    if (done) reload()
  }

  return (
    <>
      <Card
        title="Subscription plans"
        flush
        actions={<Button variant="primary" onClick={() => setEditing('new')}>Add plan</Button>}
      >
        <DataTable
          caption="Subscription plans"
          rows={data?.items}
          loading={loading}
          error={error}
          onRetry={reload}
          emptyTitle="No plans yet"
          emptyText="Add a plan whose product IDs match your store listings."
          columns={[
            { key: 'name', header: 'Plan', render: (p) => <strong>{p.name}</strong> },
            { key: 'price', header: 'Price', render: (p) => formatPrice(p.price_amount, p.currency_code) },
            { key: 'duration', header: 'Duration', render: (p) => formatDuration(p.duration_days) },
            { key: 'ids', header: 'Store product IDs', render: (p) => (
              <div className="muted">
                <div>Android: {p.android_product_id ? <code>{p.android_product_id}</code> : '—'}</div>
                <div>iOS: {p.ios_product_id ? <code>{p.ios_product_id}</code> : '—'}</div>
              </div>
            ) },
            { key: 'is_active', header: 'Status', render: (p) => <ActiveBadge active={p.is_active} /> },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (p) => (
              <div className="actions">
                <Button size="sm" onClick={() => setEditing(p)}>Edit</Button>
                <Button size="sm" onClick={() => toggle(p)} disabled={busy}>{p.is_active ? 'Disable' : 'Enable'}</Button>
              </div>
            ) },
          ]}
        />
        {data && <Pagination page={page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={setPage} />}
      </Card>
      {editing && <PlanForm plan={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={() => (setEditing(null), reload())} />}
    </>
  )
}

// ----------------------------------------------------------------- subscribers
function GrantForm({ plans, defaultUserId = '', onClose, onSaved }) {
  const [values, setValues] = useState({ user_id: defaultUserId, plan_id: '', expires_at: '' })
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateGrant(values)
    setErrors(problems)
    if (Object.keys(problems).length) return
    const body = { user_id: values.user_id.trim(), plan_id: values.plan_id }
    if (values.expires_at) body.expires_at = new Date(values.expires_at).toISOString()
    const saved = await run(() => subscriptionsService.grantManual(body), 'Manual subscription granted', { onError: (e) => setErrors(fieldErrors(e)) })
    if (saved) onSaved()
  }

  return (
    <Modal title="Grant manual subscription" onClose={onClose}>
      <form className="form" onSubmit={submit} noValidate>
        <Notice tone="warning">
          A manual grant gives a user access without a store purchase. It is recorded as <strong>manual</strong> and is never shown as a verified or paid purchase.
        </Notice>
        <TextField label="User ID" value={values.user_id} onChange={set('user_id')} error={errors.user_id} hint="Copy it from the Users page." />
        <SelectField label="Plan" value={values.plan_id} onChange={set('plan_id')} error={errors.plan_id} placeholder="Choose a plan" options={plans.map((p) => ({ value: p.id, label: p.is_active ? p.name : `${p.name} (inactive)` }))} />
        <Field label="Expires (optional)" error={errors.expires_at} hint="Leave empty to use the plan's duration from now.">
          {(a11y) => <input className="input" type="datetime-local" value={values.expires_at} onChange={(e) => set('expires_at')(e.target.value)} {...a11y} />}
        </Field>
        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>Cancel</Button>
          <Button type="submit" variant="primary" loading={busy}>Grant</Button>
        </div>
      </form>
    </Modal>
  )
}

function SubscriptionDetail({ subscription, onClose, onChanged }) {
  const { run, busy } = useAction()
  const [confirmCancel, setConfirmCancel] = useState(false)
  const history = useResource((signal) => subscriptionsService.list({ user_id: subscription.user_id, page_size: 50 }, { signal }), [subscription.user_id])
  const isManual = subscription.source === 'manual'

  async function cancel() {
    const done = await run(() => subscriptionsService.update(subscription.id, { status: 'cancelled' }), 'Subscription cancelled')
    setConfirmCancel(false)
    if (done) {
      onChanged()
      onClose()
    }
  }

  return (
    <Modal title="Subscription details" wide onClose={onClose} footer={<Button onClick={onClose}>Close</Button>}>
      <div className="stack">
        <dl style={{ display: 'grid', gridTemplateColumns: 'max-content 1fr', gap: '8px 24px', margin: 0 }}>
          <dt className="muted">Subscriber</dt><dd style={{ margin: 0 }}>{subscription.user_full_name || '—'} · {subscription.user_email || '—'}</dd>
          <dt className="muted">Plan</dt><dd style={{ margin: 0 }}>{subscription.plan_name}</dd>
          <dt className="muted">Status</dt><dd style={{ margin: 0 }}><SubscriptionStatusBadge status={subscription.status} isValid={subscription.is_valid} /></dd>
          <dt className="muted">Source</dt><dd style={{ margin: 0 }}><SourceBadge source={subscription.source} />{subscription.platform ? ` · ${subscription.platform}` : ''}</dd>
          <dt className="muted">Valid from</dt><dd style={{ margin: 0 }}>{formatDateTime(subscription.starts_at)}</dd>
          <dt className="muted">Valid until</dt><dd style={{ margin: 0 }}>{formatDateTime(subscription.expires_at)}</dd>
          <dt className="muted">Cancelled</dt><dd style={{ margin: 0 }}>{formatDateTime(subscription.cancelled_at)}</dd>
          <dt className="muted">Store transaction</dt><dd style={{ margin: 0 }}>{subscription.store_transaction_id ? <code>{subscription.store_transaction_id}</code> : '—'}</dd>
        </dl>
        {!isManual && <Notice>This is a store purchase verified by the backend against the store. Its validity can only come from the store, so it is read-only here (it can be cancelled).</Notice>}

        <div>
          <h3 style={{ marginBottom: 8 }}>Subscription history for this user</h3>
          <DataTable
            caption="Subscription history"
            rows={history.data?.items}
            loading={history.loading}
            error={history.error}
            onRetry={history.reload}
            emptyTitle="No history"
            columns={[
              { key: 'plan_name', header: 'Plan' },
              { key: 'status', header: 'Status', render: (s) => <SubscriptionStatusBadge status={s.status} isValid={s.is_valid} /> },
              { key: 'source', header: 'Source', render: (s) => <SourceBadge source={s.source} /> },
              { key: 'period', header: 'Period', render: (s) => `${formatDate(s.starts_at)} → ${formatDate(s.expires_at)}` },
            ]}
          />
        </div>

        {subscription.status !== 'cancelled' && (
          <div>
            <Button variant="danger" onClick={() => setConfirmCancel(true)}>Cancel subscription</Button>
          </div>
        )}
      </div>
      {confirmCancel && (
        <ConfirmDialog title="Cancel subscription?" confirmLabel="Cancel subscription" busy={busy} onCancel={() => setConfirmCancel(false)} onConfirm={cancel}>
          <p>The user will lose access according to the cancellation rules of this subscription. This is recorded with today's date.</p>
        </ConfirmDialog>
      )}
    </Modal>
  )
}

function SubscribersTab() {
  const [params] = useSearchParams()
  const [state, setState] = useState({ page: 1, status: '', plan_id: '', only_valid: false, user_id: params.get('user_id') ?? '' })
  const [selected, setSelected] = useState(null)
  const [granting, setGranting] = useState(false)
  const plans = useResource((signal) => plansService.list({ page_size: 100 }, { signal }), [])
  const { data, error, loading, reload } = useResource(
    (signal) =>
      subscriptionsService.list(
        { page: state.page, page_size: PAGE_SIZE, status: state.status, plan_id: state.plan_id, user_id: state.user_id.trim(), only_valid: state.only_valid || undefined },
        { signal },
      ),
    [state.page, state.status, state.plan_id, state.only_valid, state.user_id],
  )
  const planItems = plans.data?.items ?? []

  return (
    <>
      <Card title="Subscribers" flush actions={<Button variant="primary" onClick={() => setGranting(true)} disabled={planItems.length === 0}>Grant manual subscription</Button>}>
        <div className="toolbar">
          <select className="select" aria-label="Filter by status" value={state.status} onChange={(e) => setState(withFilter(state, 'status', e.target.value))}>
            <option value="">All statuses</option>
            <option value="active">Active</option>
            <option value="cancelled">Cancelled</option>
            <option value="expired">Expired</option>
          </select>
          <select className="select" aria-label="Filter by plan" value={state.plan_id} onChange={(e) => setState(withFilter(state, 'plan_id', e.target.value))}>
            <option value="">All plans</option>
            {planItems.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
          <input className="input" placeholder="Filter by user ID" aria-label="Filter by user ID" value={state.user_id} onChange={(e) => setState(withFilter(state, 'user_id', e.target.value))} />
          <label className="checkbox">
            <input type="checkbox" checked={state.only_valid} onChange={(e) => setState(withFilter(state, 'only_valid', e.target.checked))} />
            Currently valid only
          </label>
        </div>
        <DataTable
          caption="Subscribers"
          rows={data?.items}
          loading={loading}
          error={error}
          onRetry={reload}
          emptyTitle="No subscriptions found"
          emptyText="Subscriptions appear here after a verified store purchase or a manual grant."
          columns={[
            { key: 'user', header: 'User', render: (s) => (<><strong>{s.user_full_name || '—'}</strong><div className="muted">{s.user_email}</div></>) },
            { key: 'plan_name', header: 'Plan' },
            { key: 'status', header: 'Status', render: (s) => <SubscriptionStatusBadge status={s.status} isValid={s.is_valid} /> },
            { key: 'source', header: 'Source', render: (s) => <SourceBadge source={s.source} /> },
            { key: 'expires_at', header: 'Valid until', render: (s) => formatDate(s.expires_at) },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (s) => <div className="actions"><Button size="sm" onClick={() => setSelected(s)}>Details</Button></div> },
          ]}
        />
        {data && <Pagination page={state.page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={(page) => setState({ ...state, page })} />}
      </Card>
      {selected && <SubscriptionDetail subscription={selected} onClose={() => setSelected(null)} onChanged={reload} />}
      {granting && <GrantForm plans={planItems} onClose={() => setGranting(false)} onSaved={() => (setGranting(false), reload())} />}
    </>
  )
}

export default function SubscriptionsPage() {
  const [tab, setTab] = useState('subscribers')
  return (
    <>
      <PageHeader title="Subscriptions" description="Plans and subscribers. Store purchases are verified by the backend, not by admins." />
      <div className="row" role="tablist" style={{ marginBottom: 16 }}>
        <Button role="tab" aria-selected={tab === 'subscribers'} variant={tab === 'subscribers' ? 'primary' : 'default'} onClick={() => setTab('subscribers')}>Subscribers</Button>
        <Button role="tab" aria-selected={tab === 'plans'} variant={tab === 'plans' ? 'primary' : 'default'} onClick={() => setTab('plans')}>Plans</Button>
      </div>
      {tab === 'plans' ? <PlansTab /> : <SubscribersTab />}
    </>
  )
}
