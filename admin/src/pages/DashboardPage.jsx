import { useEffect } from 'react'

import { AttentionCard, FilterUsageCard, MoreInsights, QuickActions, RecentUsersCard, TopFiltersCard, UserGrowthCard } from '../components/dashboard/Panels.jsx'
import HeroBanner from '../components/dashboard/HeroBanner.jsx'
import MetricCard from '../components/dashboard/MetricCard.jsx'
import { Card } from '../components/ui/Card.jsx'
import { BarList } from '../components/ui/Charts.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { EmptyState, ErrorState, Notice } from '../components/ui/States.jsx'
import { StatSkeleton } from '../components/ui/Skeleton.jsx'
import { useInsights } from '../context/insightsContext.js'
import { useResource } from '../hooks/useResource.js'
import { dashboardService } from '../services/dashboardService.js'
import { formatDateTime, formatNumber, titleCase } from '../utils/format.js'
import { userTrends } from '../utils/dashboard.js'
import { percentOf } from '../utils/stats.js'

export default function DashboardPage() {
  const { data, error, loading, reload } = useResource((signal) => dashboardService.get({ signal }), [])
  const insights = useInsights()

  // Coming back to the dashboard refreshes the trends (the first visit is already loading them).
  const refreshInsights = insights.reload
  const insightsLoading = insights.loading
  useEffect(() => {
    if (!insightsLoading) refreshInsights()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  if (error) return <ErrorState error={error} onRetry={reload} />
  if (loading && !data) {
    return (
      <div className="stack">
        <HeroBanner />
        <StatSkeleton count={9} />
      </div>
    )
  }

  const { users, subscriptions, catalog, usage } = data
  const trends = userTrends(users, insights.data)
  const events = usage.top_event_types_last_30_days.map((e) => ({ label: titleCase(e.event_type), value: e.events }))
  const plans = subscriptions.by_plan.map((p) => ({ label: p.plan_name, value: p.active_subscribers }))
  const inactive = catalog.filters_total - catalog.filters_active
  const share = (part) => (percentOf(part, catalog.filters_total) === null ? 'No filters yet' : `${percentOf(part, catalog.filters_total)}% of total`)
  const views = insights.data?.filter_usage

  return (
    <div className="stack">
      <HeroBanner />
      <AttentionCard insights={insights} />

      <div className="grid grid--metrics">
        <MetricCard icon="users" tone="blue" label="Total Users" value={formatNumber(users.total)} trend={trends.totalUsers} hint={`${formatNumber(users.active)} active · ${formatNumber(users.admins)} admins`} />
        <MetricCard icon="user-plus" tone="purple" label="New Users (7 Days)" value={formatNumber(users.new_last_7_days)} trend={trends.newUsers} hint={`${formatNumber(users.new_last_30_days)} in 30 days`} />
        <MetricCard icon="layers" tone="indigo" label="Total Filters" value={formatNumber(catalog.filters_total)} hint={`${formatNumber(catalog.categories_total)} categories`} />
        <MetricCard icon="play" tone="green" label="Active Filters" value={formatNumber(catalog.filters_active)} hint={share(catalog.filters_active)} />
        <MetricCard icon="pause" tone="pink" label="Inactive Filters" value={formatNumber(inactive)} hint={share(inactive)} />
      </div>
      <div className="grid grid--metrics4">
        <MetricCard icon="crown" tone="amber" label="Active Subscribers" value={formatNumber(subscriptions.active_now)} hint={`${formatNumber(subscriptions.expiring_in_7_days)} expiring within 7 days`} />
        <MetricCard icon="calendar" tone="blue" label="Events (7 Days)" value={formatNumber(usage.events_last_7_days)} hint={`${formatNumber(usage.events_last_30_days)} in 30 days`} />
        <MetricCard icon="phone" tone="sky" label="Active App Users" value={formatNumber(usage.active_users_last_7_days)} hint={`${formatNumber(usage.active_users_last_30_days)} in 30 days`} />
        <MetricCard icon="eye" tone="violet" label="Filter Views" value={views ? formatNumber(views.views_last_7_days) : '—'} hint={views ? `${formatNumber(views.views_last_30_days)} in 30 days` : 'Loading…'} />
      </div>

      <div className="dash-grid">
        <UserGrowthCard insights={insights} />
        <FilterUsageCard insights={insights} />
        <QuickActions />
      </div>
      <div className="dash-grid dash-grid--2">
        <RecentUsersCard />
        <TopFiltersCard insights={insights} />
      </div>

      <MoreInsights insights={insights} />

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
        <Notice tone={data.downloads.available ? 'info' : 'warning'}>{data.downloads.note}</Notice>
      </Card>
      <p className="muted">Live figures from the backend · generated {formatDateTime(data.generated_at)}</p>
    </div>
  )
}
