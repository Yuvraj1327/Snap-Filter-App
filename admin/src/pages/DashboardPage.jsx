import DashboardInsights from '../components/DashboardInsights.jsx'
import { Card, PageHeader, StatCard } from '../components/ui/Card.jsx'
import { BarList } from '../components/ui/Charts.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { EmptyState, ErrorState, Notice } from '../components/ui/States.jsx'
import { StatSkeleton } from '../components/ui/Skeleton.jsx'
import { useResource } from '../hooks/useResource.js'
import { dashboardService } from '../services/dashboardService.js'
import { formatDateTime, formatNumber, titleCase } from '../utils/format.js'

export default function DashboardPage() {
  const { data, error, loading, reload } = useResource((signal) => dashboardService.get({ signal }), [])

  if (error) return <ErrorState error={error} onRetry={reload} />
  if (loading && !data) {
    return (
      <>
        <PageHeader title="Dashboard" />
        <StatSkeleton count={8} />
      </>
    )
  }

  const { users, subscriptions, catalog, usage, downloads } = data
  const events = usage.top_event_types_last_30_days.map((e) => ({ label: titleCase(e.event_type), value: e.events }))
  const plans = subscriptions.by_plan.map((p) => ({ label: p.plan_name, value: p.active_subscribers }))

  return (
    <div className="stack">
      <PageHeader title="Dashboard" description={`Live figures from the backend · generated ${formatDateTime(data.generated_at)}`} />

      <div className="grid grid--stats">
        <StatCard label="Total users" value={formatNumber(users.total)} hint={`${formatNumber(users.active)} active · ${formatNumber(users.admins)} admins`} />
        <StatCard label="New users (7 days)" value={formatNumber(users.new_last_7_days)} hint={`${formatNumber(users.new_last_30_days)} in 30 days`} />
        <StatCard label="Total filters" value={formatNumber(catalog.filters_total)} hint={`${formatNumber(catalog.categories_total)} categories`} />
        <StatCard label="Active filters" value={formatNumber(catalog.filters_active)} />
        <StatCard label="Inactive filters" value={formatNumber(catalog.filters_total - catalog.filters_active)} />
        <StatCard label="Active subscribers" value={formatNumber(subscriptions.active_now)} hint={`${formatNumber(subscriptions.expiring_in_7_days)} expiring within 7 days`} />
        <StatCard label="Events (7 days)" value={formatNumber(usage.events_last_7_days)} hint={`${formatNumber(usage.events_last_30_days)} in 30 days`} />
        <StatCard label="Active app users (7 days)" value={formatNumber(usage.active_users_last_7_days)} hint={`${formatNumber(usage.active_users_last_30_days)} in 30 days`} />
      </div>

      <DashboardInsights usersLast7Days={users.new_last_7_days} />

      <div className="grid grid--2">
        <Card title="Active subscribers by plan">
          {plans.length ? <BarList items={plans} /> : <EmptyState title="No plans yet">Create a subscription plan to see subscribers here.</EmptyState>}
        </Card>
        <Card title="Top app events (last 30 days)">
          {events.length ? <BarList items={events} /> : <EmptyState title="No usage events recorded yet" />}
        </Card>
      </div>

      <Card title="Subscription overview" flush>
        <DataTable
          caption="Subscription overview"
          rowKey={(r) => r.plan_id}
          rows={subscriptions.by_plan}
          emptyTitle="No subscription plans"
          columns={[
            { key: 'plan_name', header: 'Plan' },
            { key: 'active_subscribers', header: 'Active subscribers', align: 'num', render: (r) => formatNumber(r.active_subscribers) },
          ]}
        />
      </Card>

      <Card title="Downloads">
        <Notice tone={downloads.available ? 'info' : 'warning'}>{downloads.note}</Notice>
      </Card>
    </div>
  )
}
