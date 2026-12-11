import { useEffect, useState } from 'react'

import Button from '../components/ui/Button.jsx'
import { Card, PageHeader, StatCard } from '../components/ui/Card.jsx'
import { BarList, LineChart } from '../components/ui/Charts.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { ConfirmDialog } from '../components/ui/Modal.jsx'
import Pagination from '../components/ui/Pagination.jsx'
import { EmptyState, ErrorState, Notice } from '../components/ui/States.jsx'
import { StatSkeleton } from '../components/ui/Skeleton.jsx'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { referralsService } from '../services/referralsService.js'
import { defaultRange, fillDays } from '../utils/dateRange.js'
import { formatDateTime, formatNumber } from '../utils/format.js'
import { PAGE_SIZE } from '../utils/query.js'

const who = (email, name) => (
  <div>
    <strong>{name || email || 'Deleted user'}</strong>
    {name && email && <div className="muted">{email}</div>}
  </div>
)

function Summary({ resource, range }) {
  const { data, error, loading, reload } = resource
  if (error) return <ErrorState error={error} onRetry={reload} />
  if (loading && !data) return <StatSkeleton count={5} />
  const share = data.referred_share_of_users
  return (
    <>
      <div className="grid grid--stats">
        <StatCard label="Total referrals" value={formatNumber(data.total)} />
        <StatCard label="Last 7 days" value={formatNumber(data.last_7_days)} />
        <StatCard label="Last 30 days" value={formatNumber(data.last_30_days)} />
        <StatCard label="Active referrers" value={formatNumber(data.unique_referrers)} />
        <StatCard label="Users who were referred" value={share === null ? '—' : `${(share * 100).toFixed(1)}%`} hint="of all registered users" />
      </div>
      <div className="grid grid--2">
        <Card title="Referrals per day (30 days)">
          {data.series.length ? <LineChart label="Referrals per day" points={fillDays(range, data.series, 'count')} /> : <EmptyState title="No referrals in the last 30 days" />}
        </Card>
        <Card title="Top referrers">
          {data.top_referrers.length ? <BarList items={data.top_referrers.map((r) => ({ label: r.full_name || r.email || 'Deleted user', value: r.referrals }))} /> : <EmptyState title="No referrals yet" />}
        </Card>
      </div>
    </>
  )
}

export default function ReferralsPage() {
  const summary = useResource((signal) => referralsService.summary({ signal }), [])
  const [range] = useState(() => defaultRange(new Date(), 30))
  const [page, setPage] = useState(1)
  const [search, setSearch] = useState('')
  const [q, setQ] = useState('')
  const [revoking, setRevoking] = useState(null)
  const { run, busy } = useAction()

  useEffect(() => {
    const t = setTimeout(() => (setQ(search.trim()), setPage(1)), 300)
    return () => clearTimeout(t)
  }, [search])

  const list = useResource((signal) => referralsService.list({ page, page_size: PAGE_SIZE, q }, { signal }), [page, q])

  async function revoke() {
    const done = await run(() => referralsService.revoke(revoking.id), 'Referral revoked')
    if (done !== undefined) {
      setRevoking(null)
      list.reload()
      summary.reload()
    }
  }

  return (
    <div className="stack">
      <PageHeader title="Referrals" description="Who invited whom, from the referral codes customers have redeemed." />
      <Summary resource={summary} range={range} />
      <Card title="All referrals" flush>
        <div className="toolbar">
          <input className="input" type="search" placeholder="Search by email, name or code" aria-label="Search referrals" value={search} onChange={(e) => setSearch(e.target.value)} maxLength={100} />
        </div>
        <DataTable
          caption="Referrals"
          rows={list.data?.items}
          loading={list.loading}
          error={list.error}
          onRetry={list.reload}
          emptyTitle={q ? 'No referrals match' : 'No referrals yet'}
          emptyText={q ? 'Try a different search.' : 'They appear here when a customer redeems someone’s referral code.'}
          columns={[
            { key: 'referrer', header: 'Referred by', render: (r) => who(r.referrer_email, r.referrer_name) },
            { key: 'referred', header: 'New user', render: (r) => who(r.referred_email, r.referred_name) },
            { key: 'code', header: 'Code used', render: (r) => <code>{r.referral_code_used}</code> },
            { key: 'created_at', header: 'Date', render: (r) => formatDateTime(r.created_at) },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (r) => <div className="actions"><Button size="sm" variant="danger" onClick={() => setRevoking(r)}>Revoke</Button></div> },
          ]}
        />
        {list.data && <Pagination page={page} pageSize={PAGE_SIZE} total={list.data.total} disabled={list.loading} onChange={setPage} />}
      </Card>
      <Notice>Referrals are recorded as links only; this system does not define or grant referral rewards.</Notice>
      {revoking && (
        <ConfirmDialog title="Revoke this referral?" confirmLabel="Revoke" busy={busy} onCancel={() => setRevoking(null)} onConfirm={revoke}>
          <p>
            The link between <strong>{revoking.referrer_name || revoking.referrer_email}</strong> and <strong>{revoking.referred_name || revoking.referred_email}</strong> will be removed. The new user will be able to apply a referral code again.
          </p>
        </ConfirmDialog>
      )}
    </div>
  )
}
