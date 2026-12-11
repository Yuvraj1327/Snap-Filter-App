import { useEffect, useState } from 'react'

import { ActiveBadge, Badge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { Notice } from '../components/ui/States.jsx'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { featuredService } from '../services/featuredService.js'
import { filtersService } from '../services/filtersService.js'
import { reportsService } from '../services/reportsService.js'
import { formatNumber } from '../utils/format.js'

const thumb = (url) => (url ? <img className="thumb" src={url} alt="" loading="lazy" /> : <div className="thumb" aria-label="No thumbnail" />)

function OrderInput({ filter, onSave, busy }) {
  const [value, setValue] = useState(String(filter.featured_order))
  const valid = /^\d{1,5}$/.test(value)
  const changed = value !== String(filter.featured_order)
  return (
    <div className="row" style={{ gap: 6, flexWrap: 'nowrap' }}>
      <input className="input" style={{ width: 80 }} type="number" min="0" max="100000" aria-label={`Position of ${filter.name}`} aria-invalid={!valid || undefined} value={value} onChange={(e) => setValue(e.target.value)} />
      <Button size="sm" onClick={() => onSave(Number(value))} disabled={busy || !valid || !changed}>Save</Button>
    </div>
  )
}

function FeaturedList({ featured, reload }) {
  const { run, busy } = useAction()
  const { data, error, loading } = featured
  return (
    <Card title="Featured now" flush>
      <DataTable
        caption="Featured filters"
        rows={data}
        loading={loading}
        error={error}
        onRetry={reload}
        emptyTitle="No featured filters yet"
        emptyText="Feature a filter below to highlight it in the app."
        columns={[
          { key: 'thumb', header: 'Preview', render: (f) => thumb(f.thumbnail_url) },
          { key: 'name', header: 'Name', render: (f) => <strong>{f.name}</strong> },
          { key: 'category_name', header: 'Category' },
          { key: 'is_active', header: 'In the app', render: (f) => (f.is_active ? <Badge tone="success">Visible</Badge> : <Badge tone="warning">Hidden: filter is inactive</Badge>) },
          { key: 'order', header: 'Position', render: (f) => <OrderInput key={`${f.id}-${f.featured_order}`} filter={f} busy={busy} onSave={async (n) => {
            if (await run(() => featuredService.feature(f.id, n), 'Position saved')) reload()
          }} /> },
          { key: 'actions', header: <span className="sr-only">Actions</span>, render: (f) => <div className="actions"><Button size="sm" onClick={async () => {
                if (await run(() => featuredService.unfeature(f.id), `${f.name} is no longer featured`)) reload()
              }} disabled={busy}>Remove</Button></div> },
        ]}
      />
    </Card>
  )
}

function Candidates({ onChanged }) {
  const [search, setSearch] = useState('')
  const [q, setQ] = useState('')
  const { run, busy } = useAction()
  useEffect(() => {
    const t = setTimeout(() => setQ(search.trim()), 300)
    return () => clearTimeout(t)
  }, [search])
  const { data, error, loading, reload } = useResource((signal) => filtersService.list({ page: 1, page_size: 10, is_active: true, is_featured: false, q }, { signal }), [q])

  async function feature(filter) {
    if (await run(() => featuredService.feature(filter.id, 0), `${filter.name} is now featured`)) {
      reload()
      onChanged()
    }
  }
  return (
    <Card title="Add a featured filter" flush>
      <div className="toolbar">
        <input className="input" type="search" placeholder="Search active filters" aria-label="Search active filters" value={search} onChange={(e) => setSearch(e.target.value)} maxLength={100} />
        <span className="muted">Only active filters can be featured.</span>
      </div>
      <DataTable
        caption="Filters that can be featured"
        rows={data?.items}
        loading={loading}
        error={error}
        onRetry={reload}
        emptyTitle={q ? 'No active filters match' : 'Every active filter is already featured'}
        columns={[
          { key: 'thumb', header: 'Preview', render: (f) => thumb(f.thumbnail_url) },
          { key: 'name', header: 'Name', render: (f) => <strong>{f.name}</strong> },
          { key: 'category_name', header: 'Category' },
          { key: 'actions', header: <span className="sr-only">Actions</span>, render: (f) => <div className="actions"><Button size="sm" variant="primary" onClick={() => feature(f)} disabled={busy}>Feature</Button></div> },
        ]}
      />
      {data && data.total > data.items.length && <p className="muted" style={{ padding: 'var(--space-3) var(--space-5)' }}>Showing {data.items.length} of {formatNumber(data.total)}. Search to narrow the list.</p>}
    </Card>
  )
}

function Trending({ onChanged }) {
  const [windowDays, setWindowDays] = useState('7')
  const { run, busy } = useAction()
  const { data, error, loading, reload } = useResource((signal) => reportsService.trending({ window_days: windowDays, limit: 10, active_only: true }, { signal }), [windowDays])

  async function feature(row) {
    if (await run(() => featuredService.feature(row.filter_id, 0), `${row.filter_name} is now featured`)) {
      reload()
      onChanged()
    }
  }
  return (
    <Card
      title="Trending filters"
      actions={
        <select className="select" style={{ width: 'auto' }} aria-label="Trending window" value={windowDays} onChange={(e) => setWindowDays(e.target.value)}>
          <option value="7">Last 7 days</option>
          <option value="14">Last 14 days</option>
          <option value="30">Last 30 days</option>
        </select>
      }
      flush
    >
      <div style={{ padding: 'var(--space-4) var(--space-5)' }}>
        <Notice>Ranked by how often customers applied each active filter in the window, compared with the same-length window before it. Nothing here is estimated.</Notice>
      </div>
      <DataTable
        caption="Trending filters"
        rows={data?.rows}
        loading={loading}
        error={error}
        onRetry={reload}
        rowKey={(r) => r.filter_id}
        emptyTitle="No filter usage recorded in this window"
        emptyText="Trending appears once the app reports filter_applied events."
        columns={[
          { key: 'thumb', header: 'Preview', render: (r) => thumb(r.thumbnail_url) },
          { key: 'filter_name', header: 'Filter', render: (r) => <strong>{r.filter_name}</strong> },
          { key: 'events', header: 'Applied', align: 'num', render: (r) => formatNumber(r.events) },
          { key: 'previous_events', header: 'Before', align: 'num', render: (r) => formatNumber(r.previous_events) },
          { key: 'unique_users', header: 'Users', align: 'num', render: (r) => formatNumber(r.unique_users) },
          { key: 'actions', header: <span className="sr-only">Actions</span>, render: (r) => (r.is_featured ? <ActiveBadge active /> : <div className="actions"><Button size="sm" onClick={() => feature(r)} disabled={busy}>Feature</Button></div>) },
        ]}
      />
    </Card>
  )
}

export default function FeaturedPage() {
  const featured = useResource((signal) => featuredService.list({ signal }), [])
  return (
    <div className="stack">
      <PageHeader title="Featured Filters" description="Choose which filters are highlighted in the customer app, and in what order." />
      <FeaturedList featured={featured} reload={featured.reload} />
      <Candidates onChanged={featured.reload} />
      <Trending onChanged={featured.reload} />
    </div>
  )
}
