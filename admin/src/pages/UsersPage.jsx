import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'

import { ActiveBadge, Badge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { Modal, ConfirmDialog } from '../components/ui/Modal.jsx'
import Pagination from '../components/ui/Pagination.jsx'
import { ErrorState, Notice } from '../components/ui/States.jsx'
import { Skeleton } from '../components/ui/Skeleton.jsx'
import { SourceBadge, SubscriptionStatusBadge } from '../components/StatusBadges.jsx'
import { useAuth } from '../context/authContext.js'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { usersService } from '../services/usersService.js'
import { formatDate, formatDateTime, formatNumber } from '../utils/format.js'
import { boolFilter, PAGE_SIZE, withFilter } from '../utils/query.js'

function UserDetail({ userId, selfId, onClose, onChanged }) {
  const { data, error, loading, reload } = useResource((signal) => usersService.get(userId, { signal }), [userId])
  const { run, busy } = useAction()
  const [confirm, setConfirm] = useState(null) // { label, body, text }
  const isSelf = userId === selfId

  async function apply() {
    const updated = await run(() => usersService.update(userId, confirm.body), 'User updated')
    setConfirm(null)
    if (updated) {
      reload()
      onChanged()
    }
  }

  return (
    <Modal title="User details" wide onClose={onClose} footer={<Button onClick={onClose}>Close</Button>}>
      {error && <ErrorState error={error} onRetry={reload} />}
      {loading && !data && (
        <div role="status" aria-label="Loading">
          <Skeleton width="60%" height={20} />
          <div style={{ marginTop: 12 }}><Skeleton /></div>
        </div>
      )}
      {data && (
        <div className="stack">
          <dl style={{ display: 'grid', gridTemplateColumns: 'max-content 1fr', gap: '8px 24px', margin: 0 }}>
            <dt className="muted">Name</dt><dd style={{ margin: 0 }}>{data.full_name || '—'}</dd>
            <dt className="muted">Email</dt><dd style={{ margin: 0 }}>{data.email || '—'}</dd>
            <dt className="muted">User ID</dt><dd style={{ margin: 0 }}><code>{data.id}</code></dd>
            <dt className="muted">Role</dt><dd style={{ margin: 0 }}><Badge tone={data.role === 'admin' ? 'info' : 'neutral'}>{data.role}</Badge></dd>
            <dt className="muted">Status</dt><dd style={{ margin: 0 }}><ActiveBadge active={data.is_active} /></dd>
            <dt className="muted">Language</dt><dd style={{ margin: 0 }}>{data.language_code}</dd>
            <dt className="muted">Registered</dt><dd style={{ margin: 0 }}>{formatDateTime(data.created_at)}</dd>
            <dt className="muted">Referral code</dt><dd style={{ margin: 0 }}>{data.referral_code ? <code>{data.referral_code}</code> : '—'}</dd>
            <dt className="muted">Referrals made</dt><dd style={{ margin: 0 }}>{formatNumber(data.referrals_made)}{data.was_referred ? ' · was referred by another user' : ''}</dd>
            <dt className="muted">Registered devices</dt><dd style={{ margin: 0 }}>{formatNumber(data.registered_devices)}</dd>
          </dl>

          <div>
            <h3 style={{ marginBottom: 8 }}>Current subscription</h3>
            {data.current_subscription ? (
              <div className="row">
                <strong>{data.current_subscription.plan_name}</strong>
                <SubscriptionStatusBadge status={data.current_subscription.status} isValid={data.current_subscription.is_valid} />
                <SourceBadge source={data.current_subscription.source} />
                <span className="muted">
                  {formatDate(data.current_subscription.starts_at)} → {formatDate(data.current_subscription.expires_at)}
                </span>
              </div>
            ) : (
              <p className="muted">No current subscription.</p>
            )}
          </div>

          <div>
            <h3 style={{ marginBottom: 8 }}>Manage</h3>
            {isSelf ? (
              <Notice>You cannot change the role or status of your own account.</Notice>
            ) : (
              <div className="row">
                <Button
                  onClick={() => setConfirm({ label: data.is_active ? 'Disable account' : 'Enable account', body: { is_active: !data.is_active }, text: data.is_active ? 'This user will be signed out of API access and cannot use the app until re-enabled.' : 'This user will be able to use the app again.' })}
                >
                  {data.is_active ? 'Disable account' : 'Enable account'}
                </Button>
                <Button
                  onClick={() => {
                    const next = data.role === 'admin' ? 'customer' : 'admin'
                    setConfirm({ label: next === 'admin' ? 'Make admin' : 'Remove admin', body: { role: next }, text: next === 'admin' ? 'This user will get full access to this admin panel.' : 'This user will lose access to this admin panel.' })
                  }}
                >
                  {data.role === 'admin' ? 'Remove admin role' : 'Make admin'}
                </Button>
              </div>
            )}
          </div>
        </div>
      )}
      {confirm && (
        <ConfirmDialog title={confirm.label} confirmLabel="Confirm" busy={busy} onCancel={() => setConfirm(null)} onConfirm={apply}>
          <p>{confirm.text}</p>
        </ConfirmDialog>
      )}
    </Modal>
  )
}

export default function UsersPage() {
  const { admin } = useAuth()
  const [params] = useSearchParams()
  const initialQuery = (params.get('q') ?? '').slice(0, 100) // e.g. from the top-bar search
  const [state, setState] = useState({ page: 1, q: initialQuery, role: '', status: '' })
  const [search, setSearch] = useState(initialQuery)
  const [selected, setSelected] = useState(null)

  useEffect(() => {
    const t = setTimeout(() => setState((s) => (s.q === search.trim() ? s : { ...s, q: search.trim(), page: 1 })), 300)
    return () => clearTimeout(t)
  }, [search])

  const { data, error, loading, reload } = useResource(
    (signal) => usersService.list({ page: state.page, page_size: PAGE_SIZE, q: state.q, role: state.role, is_active: boolFilter(state.status) }, { signal }),
    [state.page, state.q, state.role, state.status],
  )

  return (
    <>
      <PageHeader title="Users" description="Registered accounts. Passwords and credentials are never shown." />
      <Card flush>
        <div className="toolbar">
          <input className="input" type="search" placeholder="Search by name or email" aria-label="Search users" value={search} onChange={(e) => setSearch(e.target.value)} maxLength={100} />
          <select className="select" aria-label="Filter by role" value={state.role} onChange={(e) => setState(withFilter(state, 'role', e.target.value))}>
            <option value="">All roles</option>
            <option value="customer">Customers</option>
            <option value="admin">Admins</option>
          </select>
          <select className="select" aria-label="Filter by status" value={state.status} onChange={(e) => setState(withFilter(state, 'status', e.target.value))}>
            <option value="">All statuses</option>
            <option value="true">Active</option>
            <option value="false">Disabled</option>
          </select>
        </div>
        <DataTable
          caption="Users"
          rows={data?.items}
          loading={loading}
          error={error}
          onRetry={reload}
          emptyTitle="No users found"
          emptyText={state.q || state.role || state.status ? 'Try changing or clearing the search and filters.' : 'Users appear here after they register in the app.'}
          columns={[
            { key: 'full_name', header: 'Name', render: (u) => <strong>{u.full_name || '—'}</strong> },
            { key: 'email', header: 'Email', render: (u) => u.email || '—' },
            { key: 'role', header: 'Role', render: (u) => <Badge tone={u.role === 'admin' ? 'info' : 'neutral'}>{u.role}</Badge> },
            { key: 'is_active', header: 'Status', render: (u) => <ActiveBadge active={u.is_active} /> },
            { key: 'created_at', header: 'Registered', render: (u) => formatDate(u.created_at) },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (u) => <div className="actions"><Button size="sm" onClick={() => setSelected(u.id)}>Details</Button></div> },
          ]}
        />
        {data && <Pagination page={state.page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={(page) => setState({ ...state, page })} />}
      </Card>
      {selected && <UserDetail userId={selected} selfId={admin?.user_id} onClose={() => setSelected(null)} onChanged={reload} />}
    </>
  )
}
