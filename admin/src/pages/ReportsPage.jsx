import { useMemo, useState } from 'react'
import { useSearchParams } from 'react-router-dom'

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
  { id: 'filter-analytics', label: 'Filter analytics' },
  { id: 'trending', label: 'Trending filters' },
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

const percent = (rate) => (rate === null ? '—' : `${(rate * 100).toFixed(1)}%`)

function FilterAnalyticsReport({ range }) {
  const [search, setSearch] = useState('')
  const r = useResource((signal) => reportsService.filterAnalytics(rangeParams(range), { signal }), [range.from, range.to])
  const rows = (r.data?.rows ?? []).filter((x) => x.filter_name.toLowerCase().includes(search.trim().toLowerCase()))
  return (
    <div className="stack">
      <ReportBody {...r}>
        {r.data && (
          <div className="stack">
            <div className="grid grid--stats">
              <StatCard label="Filter views" value={formatNumber(r.data.totals.views)} />
              <StatCard label="Filters applied" value={formatNumber(r.data.totals.applied)} />
              <StatCard label="Photos captured" value={formatNumber(r.data.totals.captured)} />
            </div>
            <Notice>Apply rate = times applied ÷ times viewed. It shows "—" for a filter nobody has viewed in this range.</Notice>
            <input className="input" style={{ maxWidth: 280 }} type="search" placeholder="Search filters" aria-label="Search filters" value={search} onChange={(e) => setSearch(e.target.value)} />
            <Card title="Usage per filter" flush>
              <DataTable
                caption="Filter analytics"
                rows={rows}
                rowKey={(x) => x.filter_id}
                emptyTitle={search ? 'No filters match your search' : 'No filters yet'}
                columns={[
                  { key: 'filter_name', header: 'Filter', render: (x) => <strong>{x.filter_name}</strong> },
                  { key: 'category_name', header: 'Category' },
                  { key: 'views', header: 'Views', align: 'num', render: (x) => formatNumber(x.views) },
                  { key: 'applied', header: 'Applied', align: 'num', render: (x) => formatNumber(x.applied) },
                  { key: 'captured', header: 'Photos', align: 'num', render: (x) => formatNumber(x.captured) },
                  { key: 'unique_users', header: 'Users', align: 'num', render: (x) => formatNumber(x.unique_users) },
                  { key: 'apply_rate', header: 'Apply rate', align: 'num', render: (x) => percent(x.apply_rate) },
                ]}
              />
            </Card>
          </div>
        )}
      </ReportBody>
    </div>
  )
}

function TrendingReport() {
  const [windowDays, setWindowDays] = useState('7')
  const r = useResource((signal) => reportsService.trending({ window_days: windowDays, limit: 25, active_only: true }, { signal }), [windowDays])
  return (
    <div className="stack">
      <select className="select" style={{ width: 'auto', maxWidth: 200 }} aria-label="Trending window" value={windowDays} onChange={(e) => setWindowDays(e.target.value)}>
        <option value="7">Last 7 days</option>
        <option value="14">Last 14 days</option>
        <option value="30">Last 30 days</option>
      </select>
      <Notice>Trending ignores the date range above: it compares the last N days with the N days before, using filter_applied events on active filters.</Notice>
      <ReportBody {...r}>
        {r.data && (
          <Card title="Trending filters" flush>
            <DataTable
              caption="Trending filters"
              rows={r.data.rows}
              rowKey={(x) => x.filter_id}
              emptyTitle="No filter usage in this window"
              columns={[
                { key: 'filter_name', header: 'Filter', render: (x) => <strong>{x.filter_name}</strong> },
                { key: 'category_name', header: 'Category' },
                { key: 'events', header: 'Applied', align: 'num', render: (x) => formatNumber(x.events) },
                { key: 'previous_events', header: 'Previous period', align: 'num', render: (x) => formatNumber(x.previous_events) },
                { key: 'change', header: 'Change', align: 'num', render: (x) => <span className={x.events >= x.previous_events ? 'delta--up' : 'delta--down'}>{x.events >= x.previous_events ? '+' : '−'}{formatNumber(Math.abs(x.events - x.previous_events))}</span> },
                { key: 'unique_users', header: 'Users', align: 'num', render: (x) => formatNumber(x.unique_users) },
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
  const [params, setParams] = useSearchParams()
  const requested = params.get('tab')
  const tab = TABS.some((t) => t.id === requested) ? requested : 'users' // the sidebar links straight to a tab
  const setTab = (id) => setParams({ tab: id }, { replace: true })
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
      {tab === 'filter-analytics' && <FilterAnalyticsReport range={range} />}
      {tab === 'trending' && <TrendingReport />}
      {tab === 'downloads' && <DownloadsReport range={range} />}
    </div>
  )
}
