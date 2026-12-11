import { useState } from 'react'
import { Link } from 'react-router-dom'

import { ActiveBadge } from '../ui/Badge.jsx'
import { Card } from '../ui/Card.jsx'
import { BarList, DonutChart, LineChart } from '../ui/Charts.jsx'
import DataTable from '../ui/DataTable.jsx'
import Icon from '../ui/Icon.jsx'
import { EmptyState, ErrorState, Notice } from '../ui/States.jsx'
import { Skeleton } from '../ui/Skeleton.jsx'
import { useProfile } from '../../context/profileContext.js'
import { useResource } from '../../hooks/useResource.js'
import { usersService } from '../../services/usersService.js'
import { visibleAlerts } from '../../utils/alerts.js'
import { defaultRange, fillDays } from '../../utils/dateRange.js'
import { formatDate, formatDateTime, formatNumber } from '../../utils/format.js'
import { percentOf, sumWindow } from '../../utils/stats.js'

const sum = (rows, key) => rows.reduce((n, r) => n + r[key], 0)

// Every panel that needs the insights resource shows the same loading / error states.
function WithInsights({ insights, title, actions, children }) {
  const { data, error, loading, reload } = insights
  return (
    <Card title={title} actions={actions}>
      {error && !data ? <ErrorState error={error} onRetry={reload} /> : loading && !data ? <div role="status" aria-label="Loading"><Skeleton height={150} /></div> : children(data)}
    </Card>
  )
}

export function AttentionCard({ insights }) {
  const { preferences } = useProfile()
  const data = insights.data
  if (!data) return null
  const alerts = visibleAlerts(data, sumWindow(data.registrations, 'count', data.generated_at, 7), preferences)
  if (alerts.length === 0) return null
  return (
    <Card title="Needs your attention">
      <div className="alert-list">
        {alerts.map((a) => (
          <Notice key={a.kind} tone={a.severity === 'warning' ? 'warning' : 'info'}>
            {a.message} {a.to && <Link to={a.to}>Open</Link>}
          </Notice>
        ))}
      </div>
    </Card>
  )
}

const RANGES = [
  { value: '7', label: 'Last 7 Days' },
  { value: '14', label: 'Last 14 Days' },
  { value: '30', label: 'Last 30 Days' },
]

export function UserGrowthCard({ insights }) {
  const [days, setDays] = useState('7')
  const select = (
    <select className="select select--compact" aria-label="User growth period" value={days} onChange={(e) => setDays(e.target.value)}>
      {RANGES.map((r) => <option key={r.value} value={r.value}>{r.label}</option>)}
    </select>
  )
  return (
    <WithInsights insights={insights} title={<span className="card-title"><Icon name="users" size={18} /> User Growth</span>} actions={select}>
      {(data) => {
        const all = fillDays(defaultRange(new Date(data.generated_at), data.days), data.registrations, 'count')
        const points = all.slice(-Number(days))
        const total = points.reduce((n, p) => n + p.value, 0)
        return (
          <>
            <p className="muted card-sub">{formatNumber(total)} new user(s) in this period</p>
            <LineChart label={`New registrations per day, last ${days} days`} points={points} />
          </>
        )
      }}
    </WithInsights>
  )
}

export function FilterUsageCard({ insights }) {
  return (
    <WithInsights insights={insights} title={<span className="card-title"><Icon name="pie" size={18} /> Filter Usage</span>}>
      {(data) => {
        const total = data.filter_usage.applied_last_30_days
        const top = data.popular_filters[0]
        const topEvents = Math.min(top?.events ?? 0, total)
        const items = [{ label: 'Top Filter', value: topEvents }, { label: 'Others', value: Math.max(0, total - topEvents) }]
        const pct = (value) => (percentOf(value, total) === null ? '—' : `${percentOf(value, total)}%`)
        return (
          <div className="usage">
            <DonutChart items={items} center={formatNumber(total)} caption="Total Uses" label={`Filters applied in the last 30 days: ${total}`} />
            <ul className="usage__legend">
              {items.map((item, i) => (
                <li key={item.label}>
                  <span className={`dot dot--${i + 1}`} aria-hidden="true" />
                  <span title={i === 0 ? top?.filter_name : undefined}>{item.label}</span>
                  <strong>{pct(item.value)}</strong>
                </li>
              ))}
              <li className="muted usage__note">Filters applied, last 30 days</li>
            </ul>
          </div>
        )
      }}
    </WithInsights>
  )
}

const ACTIONS = [
  { to: '/filters?new=1', label: 'Upload Filter', icon: 'upload', tone: 'blue' },
  { to: '/categories?new=1', label: 'Add Category', icon: 'folder-plus', tone: 'purple' },
  { to: '/featured', label: 'Feature Filter', icon: 'star', tone: 'amber' },
  { to: '/notifications?new=1', label: 'Send Notification', icon: 'megaphone', tone: 'green' },
]

export function QuickActions() {
  return (
    <Card title={<span className="card-title"><Icon name="settings" size={18} /> Quick Actions</span>}>
      <div className="quick">
        {ACTIONS.map((a) => (
          <Link key={a.label} to={a.to} className={`quick__tile quick__tile--${a.tone}`}>
            <Icon name={a.icon} size={24} />
            {a.label}
          </Link>
        ))}
      </div>
    </Card>
  )
}

export function RecentUsersCard() {
  const { data, error, loading, reload } = useResource((signal) => usersService.list({ page: 1, page_size: 5 }, { signal }), [])
  return (
    <Card title={<span className="card-title"><Icon name="users" size={18} /> Recent Users</span>} actions={<Link className="link-arrow" to="/users">View All <Icon name="arrow-right" size={14} /></Link>} flush>
      <DataTable
        caption="Recent users"
        rows={data?.items}
        loading={loading}
        error={error}
        onRetry={reload}
        emptyTitle="No users yet"
        columns={[
          { key: 'user', header: 'User', render: (u) => <span className="who"><span className="avatar avatar--sm" aria-hidden="true">{(u.full_name || u.email || 'U')[0].toUpperCase()}</span><strong>{u.full_name || '—'}</strong></span> },
          { key: 'email', header: 'Email', render: (u) => u.email ?? '—' },
          { key: 'created_at', header: 'Joined', render: (u) => formatDateTime(u.created_at) },
          { key: 'is_active', header: 'Status', render: (u) => <ActiveBadge active={u.is_active} /> },
        ]}
      />
    </Card>
  )
}

export function TopFiltersCard({ insights }) {
  return (
    <WithInsights insights={insights} title={<span className="card-title"><Icon name="star" size={18} /> Top Filters (Last 30 Days)</span>} actions={<Link className="link-arrow" to="/reports?tab=filter-analytics">View All <Icon name="arrow-right" size={14} /></Link>}>
      {(data) =>
        data.popular_filters.length ? (
          <BarList items={data.popular_filters.map((f) => ({ label: f.filter_name, value: f.events }))} />
        ) : (
          <EmptyState title="No filter data yet">Filter usage will appear here once users start using them.</EmptyState>
        )
      }
    </WithInsights>
  )
}

// Everything the headline tiles do not cover: new filters and the activity, subscription and referral trends.
export function MoreInsights({ insights }) {
  const { data } = insights
  if (!data) return null
  const range = defaultRange(new Date(data.generated_at), data.days)
  const trend = (title, rows, key, label, empty) => (
    <Card title={title}>{rows.length ? <LineChart label={label} points={fillDays(range, rows, key)} /> : <EmptyState title={empty} />}</Card>
  )
  return (
    <>
      <div className="grid grid--2">
        {trend(`User activity (${data.days} days)`, data.activity, 'active_users', 'Active users per day', 'No app activity recorded in this period')}
        <Card title="Recently added filters" flush>
          <DataTable
            caption="Recently added filters"
            rows={data.recent_filters}
            emptyTitle="No filters yet"
            columns={[
              { key: 'name', header: 'Filter', render: (f) => <strong>{f.name}</strong> },
              { key: 'category_name', header: 'Category' },
              { key: 'is_active', header: 'Status', render: (f) => <ActiveBadge active={f.is_active} /> },
              { key: 'created_at', header: 'Added', render: (f) => formatDate(f.created_at) },
            ]}
          />
        </Card>
      </div>
      <div className="grid grid--2">
        {trend(`Subscription trend (${formatNumber(sum(data.subscriptions, 'new_subscriptions'))} new)`, data.subscriptions, 'new_subscriptions', 'New subscriptions per day', 'No new subscriptions in this period')}
        {trend(`Referral activity (${formatNumber(sum(data.referrals.series, 'count'))} in period)`, data.referrals.series, 'count', 'Referrals per day', 'No referrals in this period')}
      </div>
    </>
  )
}
