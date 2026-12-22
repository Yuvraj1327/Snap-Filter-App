import { useEffect, useState } from 'react'

import { Badge } from '../ui/Badge.jsx'
import Button from '../ui/Button.jsx'
import { Card } from '../ui/Card.jsx'
import DataTable from '../ui/DataTable.jsx'
import Pagination from '../ui/Pagination.jsx'
import { useToast } from '../ui/toastContext.js'
import { useResource } from '../../hooks/useResource.js'
import { revenueService } from '../../services/revenueService.js'
import { rangeParams } from '../../utils/dateRange.js'
import { errorMessage } from '../../utils/errors.js'
import { formatDateTime, formatNumber, formatPrice, titleCase } from '../../utils/format.js'
import { PAGE_SIZE, withFilter } from '../../utils/query.js'
import { csvFilename, MAX_EXPORT_ROWS, platformLabel, transactionsToCsv } from '../../utils/revenue.js'

function download(filename, text) {
  const url = URL.createObjectURL(new Blob(['\ufeff', text], { type: 'text/csv;charset=utf-8' })) // BOM: Excel reads UTF-8
  const link = document.createElement('a')
  link.href = url
  link.download = filename
  document.body.append(link)
  link.click()
  link.remove()
  URL.revokeObjectURL(url)
}

// Store-verified purchases in the selected range (the parent remounts this on a new range, which restarts at page 1), with search, store and plan filters and a CSV report of exactly what is listed.
export default function RevenueTransactions({ range, plans }) {
  const toast = useToast()
  const [state, setState] = useState({ page: 1, q: '', platform: '', plan_id: '' })
  const [search, setSearch] = useState('')
  const [exporting, setExporting] = useState(false)

  useEffect(() => {
    const t = setTimeout(() => setState((s) => (s.q === search.trim() ? s : { ...s, q: search.trim(), page: 1 })), 300)
    return () => clearTimeout(t)
  }, [search])
  const params = { ...rangeParams(range), q: state.q, platform: state.platform, plan_id: state.plan_id }
  const { data, error, loading, reload } = useResource((signal) => revenueService.transactions({ ...params, page: state.page, page_size: PAGE_SIZE }, { signal }), [range.from, range.to, state.page, state.q, state.platform, state.plan_id])
  const filtered = Boolean(state.q || state.platform || state.plan_id)

  async function exportCsv() {
    setExporting(true)
    try {
      const rows = []
      let total = 0
      for (let page = 1; rows.length < MAX_EXPORT_ROWS; page += 1) {
        const res = await revenueService.transactions({ ...params, page, page_size: 100 })
        total = res.total
        rows.push(...res.items)
        if (res.items.length === 0 || rows.length >= res.total) break
      }
      const shown = rows.slice(0, MAX_EXPORT_ROWS)
      download(csvFilename(range), transactionsToCsv(shown))
      if (total > shown.length) toast.info(`Exported the newest ${formatNumber(shown.length)} of ${formatNumber(total)} purchases. Narrow the date range for the rest.`)
      else toast.success(`Exported ${formatNumber(shown.length)} purchase${shown.length === 1 ? '' : 's'}`)
    } catch (e) {
      toast.error(errorMessage(e))
    } finally {
      setExporting(false)
    }
  }

  return (
    <Card title="Transaction history" flush actions={<Button onClick={exportCsv} loading={exporting} disabled={!data?.total} title="Download the listed purchases (with the current filters) as a CSV file">Export CSV</Button>}>
      <div className="toolbar">
        <input className="input" type="search" placeholder="Search by user email or store transaction ID" aria-label="Search transactions" value={search} onChange={(e) => setSearch(e.target.value)} maxLength={100} />
        <select className="select" aria-label="Filter by store" value={state.platform} onChange={(e) => setState(withFilter(state, 'platform', e.target.value))}>
          <option value="">All stores</option>
          <option value="android">Google Play</option>
          <option value="ios">App Store</option>
        </select>
        <select className="select" aria-label="Filter by plan" value={state.plan_id} onChange={(e) => setState(withFilter(state, 'plan_id', e.target.value))}>
          <option value="">All plans</option>
          {(plans ?? []).map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
        </select>
      </div>
      <DataTable
        caption="Store purchases"
        rows={data?.items}
        loading={loading}
        error={error}
        onRetry={reload}
        emptyTitle={filtered ? 'No purchases match' : 'No store purchases in this range'}
        emptyText={filtered ? 'Try changing or clearing the search and filters.' : 'A purchase appears here once Google Play or the App Store has confirmed it to the backend. Manual grants are not listed.'}
        columns={[
          { key: 'recorded_at', header: 'Recorded', render: (t) => formatDateTime(t.recorded_at) },
          { key: 'user', header: 'User', render: (t) => t.user_email ?? '—' },
          { key: 'plan', header: 'Plan', render: (t) => t.plan_name },
          { key: 'platform', header: 'Store', render: (t) => <Badge tone="info">{platformLabel(t.platform)}</Badge> },
          { key: 'status', header: 'Status', render: (t) => <Badge tone={t.is_valid ? 'success' : 'neutral'}>{t.is_valid ? 'Valid' : titleCase(t.status)}</Badge> },
          { key: 'txn', header: 'Store transaction', render: (t) => <code title={t.store_transaction_id}>{t.store_transaction_id.length > 18 ? `${t.store_transaction_id.slice(0, 18)}…` : t.store_transaction_id}</code> },
          { key: 'amount', header: 'Amount (reference price)', align: 'num', render: (t) => formatPrice(t.amount, t.currency) },
        ]}
      />
      {data && <Pagination page={state.page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={(page) => setState({ ...state, page })} />}
    </Card>
  )
}
