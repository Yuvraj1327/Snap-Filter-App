import { useMemo, useState } from 'react'

import { Card, PageHeader, StatCard } from '../components/ui/Card.jsx'
import { LineChart } from '../components/ui/Charts.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import DateRangeFilter from '../components/ui/DateRangeFilter.jsx'
import { EmptyState, ErrorState, Notice } from '../components/ui/States.jsx'
import { Skeleton } from '../components/ui/Skeleton.jsx'
import { useResource } from '../hooks/useResource.js'
import { reportsService } from '../services/reportsService.js'
import { defaultRange, fillDays, rangeParams } from '../utils/dateRange.js'
import { formatNumber, titleCase } from '../utils/format.js'

const TABS = [
  { id: 'users', label: 'Registered users' },
  { id: 'usage', label: 'App usage' },
  { id: 'filters', label: 'Filter usage' },
  { id: 'downloads', label: 'Downloads' },
]

function ReportBody({ loading, error, reload, data, children }) {
  if (error) return <ErrorState error={error} onRetry={reload} />
  if (loading && !data) return <div role="status" aria-label="Loading"><Skeleton height={180} /></div>
  return <div style={loading ? { opacity: 0.6 } : undefined}>{children}</div>
}

function UsersReport({ range }) {
  const r = useResource((signal) => reportsService.users(rangeParams(range), { signal }), [range.from, range.to])
  return (
    <ReportBody {...r}>
      {r.data && (
        <div className="stack">
          <div className="grid grid--stats">
            <StatCard label="Registered users (all time)" value={formatNumber(r.data.total_registered)} />
            <StatCard label="New in range" value={formatNumber(r.data.series.reduce((n, p) => n + p.count, 0))} hint={`${r.data.date_from} → ${r.data.date_to}`} />
          </div>
          <Card title="New registrations per day">
            {r.data.series.length ? <LineChart label="New registrations per day" points={fillDays(range, r.data.series, 'count')} /> : <EmptyState title="No registrations in this range" />}
          </Card>
        </div>
      )}
    </ReportBody>
  )
}

function UsageReport({ range }) {
  const [eventType, setEventType] = useState('')
  const [platform, setPlatform] = useState('')
  const r = useResource(
    (signal) => reportsService.usage({ ...rangeParams(range), event_type: eventType.trim(), platform }, { signal }),
    [range.from, range.to, eventType, platform],
  )
  const perDay = useMemo(() => {
    const totals = new Map()
    for (const p of r.data?.series ?? []) totals.set(p.day, (totals.get(p.day) ?? 0) + p.events)
    return [...totals].map(([day, events]) => ({ day, events }))
  }, [r.data])
  return (
    <div className="stack">
      <div className="row">
        <input className="input" style={{ maxWidth: 240 }} placeholder="Event type (e.g. filter_applied)" aria-label="Event type" value={eventType} onChange={(e) => setEventType(e.target.value)} />
        <select className="select" style={{ width: 'auto' }} aria-label="Platform" value={platform} onChange={(e) => setPlatform(e.target.value)}>
          <option value="">All platforms</option>
          <option value="android">Android</option>
          <option value="ios">iOS</option>
        </select>
      </div>
      <ReportBody {...r}>
        {r.data && (
          <div className="stack">
            <div className="grid grid--stats">
              <StatCard label="Total events" value={formatNumber(r.data.total_events)} />
              <StatCard label="Unique users" value={formatNumber(r.data.unique_users)} />
            </div>
            <Card title="Events per day">
              {perDay.length ? <LineChart label="Events per day" points={fillDays(range, perDay, 'events')} /> : <EmptyState title="No usage events in this range" />}
            </Card>
            <Card title="Breakdown" flush>
              <DataTable
                caption="Usage breakdown"
                rows={r.data.series}
                rowKey={(p) => `${p.day}-${p.event_type}`}
                emptyTitle="No usage events in this range"
                columns={[
                  { key: 'day', header: 'Day' },
                  { key: 'event_type', header: 'Event', render: (p) => titleCase(p.event_type) },
                  { key: 'events', header: 'Events', align: 'num', render: (p) => formatNumber(p.events) },
                  { key: 'unique_users', header: 'Unique users', align: 'num', render: (p) => formatNumber(p.unique_users) },
                ]}
              />
            </Card>
          </div>
        )}
      </ReportBody>
    </div>
  )
}

function FiltersReport({ range }) {
  const [search, setSearch] = useState('')
  const r = useResource((signal) => reportsService.filters({ ...rangeParams(range), limit: 200 }, { signal }), [range.from, range.to])
  const rows = (r.data?.rows ?? []).filter((x) => x.filter_name.toLowerCase().includes(search.trim().toLowerCase()))
  return (
    <div className="stack">
      <input className="input" style={{ maxWidth: 280 }} type="search" placeholder="Search filters" aria-label="Search filters" value={search} onChange={(e) => setSearch(e.target.value)} />
      <ReportBody {...r}>
        {r.data && (
          <Card title={`Most used filters (${titleCase(r.data.event_type)})`} flush>
            <DataTable
              caption="Filter usage"
              rows={rows}
              rowKey={(x) => x.filter_id}
              emptyTitle={search ? 'No filters match your search' : 'No filter usage recorded in this range'}
              columns={[
                { key: 'filter_name', header: 'Filter', render: (x) => <strong>{x.filter_name}</strong> },
                { key: 'events', header: 'Times used', align: 'num', render: (x) => formatNumber(x.events) },
                { key: 'unique_users', header: 'Unique users', align: 'num', render: (x) => formatNumber(x.unique_users) },
              ]}
            />
          </Card>
        )}
      </ReportBody>
    </div>
  )
}

function DownloadsReport({ range }) {
  const r = useResource((signal) => reportsService.downloads(rangeParams(range), { signal }), [range.from, range.to])
  const perDay = useMemo(() => {
    const totals = new Map()
    for (const p of r.data?.series ?? []) totals.set(p.day, (totals.get(p.day) ?? 0) + p.first_opens)
    return [...totals].map(([day, first_opens]) => ({ day, first_opens }))
  }, [r.data])
  return (
    <ReportBody {...r}>
      {r.data && (
        <div className="stack">
          <Notice tone={r.data.data_available ? 'info' : 'warning'}>{r.data.note}</Notice>
          {r.data.data_available ? (
            <>
              <StatCard label="First opens in range" value={formatNumber(r.data.total_first_opens)} />
              <Card title="First opens per day">
                <LineChart label="First opens per day" points={fillDays(range, perDay, 'first_opens')} />
              </Card>
            </>
          ) : (
            <EmptyState title="No download data available">Store download counts come from Google Play Console / App Store Connect and are not available to this panel.</EmptyState>
          )}
        </div>
      )}
    </ReportBody>
  )
}

export default function ReportsPage() {
  const [tab, setTab] = useState('users')
  const [range, setRange] = useState(() => defaultRange())
  return (
    <div className="stack">
      <PageHeader title="Reports & Analytics" description="Figures are computed by the backend from recorded data for the chosen range." />
      <Card>
        <DateRangeFilter value={range} onApply={setRange} />
      </Card>
      <div className="row" role="tablist">
        {TABS.map((t) => (
          <button key={t.id} type="button" role="tab" aria-selected={tab === t.id} className={`btn${tab === t.id ? ' btn--primary' : ''}`} onClick={() => setTab(t.id)}>
            {t.label}
          </button>
        ))}
      </div>
      {tab === 'users' && <UsersReport range={range} />}
      {tab === 'usage' && <UsageReport range={range} />}
      {tab === 'filters' && <FiltersReport range={range} />}
      {tab === 'downloads' && <DownloadsReport range={range} />}
    </div>
  )
}
