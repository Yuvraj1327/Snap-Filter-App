import { Link } from 'react-router-dom'

import { ActiveBadge } from './ui/Badge.jsx'
import { Card, StatCard } from './ui/Card.jsx'
import { BarList, LineChart } from './ui/Charts.jsx'
import DataTable from './ui/DataTable.jsx'
import { EmptyState, ErrorState, Notice } from './ui/States.jsx'
import { StatSkeleton } from './ui/Skeleton.jsx'
import { useProfile } from '../context/profileContext.js'
import { useResource } from '../hooks/useResource.js'
import { dashboardService } from '../services/dashboardService.js'
import { defaultRange, fillDays } from '../utils/dateRange.js'
import { visibleAlerts } from '../utils/alerts.js'
import { formatDate, formatNumber } from '../utils/format.js'

const sum = (rows, key) => rows.reduce((n, r) => n + r[key], 0)

export default function DashboardInsights({ usersLast7Days }) {
  const { preferences } = useProfile()
  const { data, error, loading, reload } = useResource((signal) => dashboardService.insights({ days: 30 }, { signal }), [])

  if (error) return <Card title="Trends & activity"><ErrorState error={error} onRetry={reload} /></Card>
  if (loading && !data) return <StatSkeleton count={4} />

  const range = defaultRange(new Date(data.generated_at), data.days)
  const alerts = visibleAlerts(data, usersLast7Days, preferences)
  const u = data.filter_usage
  const trend = (title, rows, key, label, empty) => (
    <Card title={title}>{rows.length ? <LineChart label={label} points={fillDays(range, rows, key)} /> : <EmptyState title={empty} />}</Card>
  )

  return (
    <>
      {alerts.length > 0 && (
        <Card title="Needs your attention">
          <div className="alert-list">
            {alerts.map((a) => (
              <Notice key={a.kind} tone={a.severity === 'warning' ? 'warning' : 'info'}>
                {a.message} {a.to && <Link to={a.to}>Open</Link>}
              </Notice>
            ))}
          </div>
        </Card>
      )}

      <div className="grid grid--stats">
        <StatCard label="Filter views (7 days)" value={formatNumber(u.views_last_7_days)} hint={`${formatNumber(u.views_last_30_days)} in 30 days`} />
        <StatCard label="Filters applied (7 days)" value={formatNumber(u.applied_last_7_days)} hint={`${formatNumber(u.applied_last_30_days)} in 30 days`} />
        <StatCard label="Photos captured (7 days)" value={formatNumber(u.captured_last_7_days)} hint={`${formatNumber(u.captured_last_30_days)} in 30 days`} />
        <StatCard label="Referrals" value={formatNumber(data.referrals.total)} hint={`${formatNumber(data.referrals.last_7_days)} in 7 days · ${formatNumber(data.referrals.last_30_days)} in 30 days`} />
      </div>

      <div className="grid grid--2">
        <Card title="Most popular filters (applied, 30 days)">
          {data.popular_filters.length ? <BarList items={data.popular_filters.map((f) => ({ label: f.filter_name, value: f.events }))} /> : <EmptyState title="No filter usage recorded yet" />}
        </Card>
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
        {trend(`New registrations (${data.days} days · ${formatNumber(sum(data.registrations, 'count'))} total)`, data.registrations, 'count', 'New registrations per day', 'No registrations in this period')}
        {trend(`User activity (active users per day)`, data.activity, 'active_users', 'Active users per day', 'No app activity recorded in this period')}
      </div>
      <div className="grid grid--2">
        {trend(`Subscription trend (${formatNumber(sum(data.subscriptions, 'new_subscriptions'))} new)`, data.subscriptions, 'new_subscriptions', 'New subscriptions per day', 'No new subscriptions in this period')}
        {trend(`Referral activity (${formatNumber(sum(data.referrals.series, 'count'))} in period)`, data.referrals.series, 'count', 'Referrals per day', 'No referrals in this period')}
      </div>
    </>
  )
}
