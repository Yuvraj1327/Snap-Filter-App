import { useState } from 'react'

import MonetizationStatus from '../components/revenue/MonetizationStatus.jsx'
import RevenueTransactions from '../components/revenue/RevenueTransactions.jsx'
import MetricCard from '../components/dashboard/MetricCard.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import { BarList, LineChart } from '../components/ui/Charts.jsx'
import DateRangeFilter from '../components/ui/DateRangeFilter.jsx'
import { StatSkeleton } from '../components/ui/Skeleton.jsx'
import { EmptyState, ErrorState, Notice } from '../components/ui/States.jsx'
import { useResource } from '../hooks/useResource.js'
import { plansService } from '../services/plansService.js'
import { revenueService } from '../services/revenueService.js'
import { defaultRange, rangeParams } from '../utils/dateRange.js'
import { formatDateTime, formatPrice } from '../utils/format.js'
import { currenciesOf, dailySeries, formatTotals, monthlyItems, planItems, platformItems, purchasesHint, yearlyItems } from '../utils/revenue.js'

function Breakdown({ title, items, currency, empty }) {
  return (
    <Card title={title}>
      {items.length ? (
        <div className="bar-list--money">
          <BarList items={items} valueLabel={(v) => formatPrice(v, currency)} />
        </div>
      ) : (
        <EmptyState title={empty} />
      )}
    </Card>
  )
}

export default function RevenuePage() {
  const [range, setRange] = useState(() => defaultRange())
  const [picked, setPicked] = useState('')
  const overview = useResource((signal) => revenueService.overview(rangeParams(range), { signal }), [range.from, range.to])
  const plans = useResource((signal) => plansService.list({ page: 1, page_size: 100 }, { signal }), [])

  const { data, error, loading, reload } = overview
  const header = <PageHeader title="Revenue Management" description="Store-verified subscription purchases: totals, trends, sources and a transaction history. Figures are estimates from plan reference prices." />
  if (error) return <>{header}<ErrorState error={error} onRetry={reload} /></>
  if (loading && !data) return <>{header}<StatSkeleton count={4} /></>

  const m = data.monetization
  const currencies = currenciesOf(data)
  const currency = currencies.includes(picked) ? picked : (currencies[0] ?? '')
  const series = currency ? dailySeries(data, currency) : []
  const rangeTotal = data.selected_range.find((t) => t.currency === currency)

  return (
    <>
      {header}
      <div className="stack">
      <div className="grid grid--metrics4">
        <MetricCard icon="wallet" tone="green" label="Total revenue (all time)" value={formatTotals(data.all_time)} hint={purchasesHint(data.all_time)} />
        <MetricCard icon="calendar" tone="blue" label="This month" value={formatTotals(data.this_month)} hint={purchasesHint(data.this_month)} />
        <MetricCard icon="bar-chart" tone="violet" label="This year" value={formatTotals(data.this_year)} hint={purchasesHint(data.this_year)} />
        <MetricCard icon="crown" tone="amber" label="Selected range" value={formatTotals(data.selected_range)} hint={`${purchasesHint(data.selected_range)} · ${data.date_from} to ${data.date_to}`} />
      </div>

      {!m.has_revenue_data && (
        <Notice tone="warning">
          <strong>No store purchase has been recorded yet</strong>, so every figure below is empty. Nothing is estimated or shown as a placeholder. Purchases appear
          automatically once store verification is configured and customers subscribe (see Monetization status below).
        </Notice>
      )}

      <Card title="Report period" actions={<span className="muted">Generated {formatDateTime(data.generated_at)}</span>}>
        <div className="revenue-toolbar">
          <DateRangeFilter value={range} onApply={setRange} />
          {currencies.length > 1 && (
            <label className="row">
              <span className="muted">Currency</span>
              <select className="select" aria-label="Currency for the charts" value={currency} onChange={(e) => setPicked(e.target.value)} style={{ width: 'auto' }}>
                {currencies.map((c) => <option key={c} value={c}>{c}</option>)}
              </select>
            </label>
          )}
        </div>
      </Card>

      <div className="grid grid--2">
        <Card title={`Revenue overview${currency ? ` (${currency})` : ''}`}>
          {series.length && rangeTotal ? (
            <>
              <LineChart points={series} label={`Daily revenue in ${currency}, ${data.date_from} to ${data.date_to}`} />
              <p className="muted">{formatPrice(rangeTotal.amount, currency)} from {rangeTotal.transactions} purchase{rangeTotal.transactions === 1 ? '' : 's'} in the selected range.</p>
            </>
          ) : (
            <EmptyState title="No purchases in this range">Choose another period, or wait for the first verified store purchase.</EmptyState>
          )}
        </Card>
        <div className="stack">
          <Breakdown title="Revenue by store" items={platformItems(data, currency)} currency={currency} empty="No purchases in this range" />
          <Breakdown title="Revenue by plan" items={planItems(data, currency)} currency={currency} empty="No purchases in this range" />
          {data.manual_grants_in_range > 0 && <p className="muted">{data.manual_grants_in_range} manual grant(s) in this range are not revenue and are not counted.</p>}
        </div>
      </div>

      <div className="grid grid--2">
        <Breakdown title="Monthly revenue (last 12 months)" items={monthlyItems(data, currency)} currency={currency} empty="No purchases in the last 12 months" />
        <Breakdown title="Yearly revenue" items={yearlyItems(data, currency)} currency={currency} empty="No purchases recorded yet" />
      </div>

      <RevenueTransactions key={`${range.from}:${range.to}`} range={range} plans={plans.data?.items} />
      <MonetizationStatus monetization={m} />
      </div>
    </>
  )
}
