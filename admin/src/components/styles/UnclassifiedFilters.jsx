import { useState } from 'react'

import { Badge } from '../ui/Badge.jsx'
import Button from '../ui/Button.jsx'
import { Card } from '../ui/Card.jsx'
import DataTable from '../ui/DataTable.jsx'
import Pagination from '../ui/Pagination.jsx'
import { useAction } from '../../hooks/useAction.js'
import { useResource } from '../../hooks/useResource.js'
import { formatDate } from '../../utils/format.js'
import { typeBadge } from '../../utils/model3d.js'
import { PAGE_SIZE } from '../../utils/query.js'
import { statusBadge } from '../../utils/styles.js'

// Filters that already exist in the app but were added by hand, so they carry no hair/beard type and are not counted in the
// section above. They are real records read from the database; giving one a type only sets its type (files, category and publish
// state stay as they are). Customers see no difference.
export default function UnclassifiedFilters({ section, service, onChanged }) {
  const [page, setPage] = useState(1)
  const { run, busy } = useAction()
  const list = useResource((signal) => service.listUnclassified({ page, page_size: PAGE_SIZE }, { signal }), [page])
  const isBeard = section.kind === 'beard'

  async function classify(item, style) {
    const done = await run(() => service.classify(item.id, style), `${item.name} is now a ${style === 'moustache' ? 'moustache' : section.singular}`)
    if (done) {
      if (list.data?.items.length === 1 && page > 1) setPage(page - 1)
      list.reload()
      onChanged()
    }
  }

  if (!list.loading && !list.error && list.data?.total === 0) return null
  return (
    <Card title={`Filters with no type yet${list.data ? ` (${list.data.total})` : ''}`} flush>
      <p className="muted" style={{ padding: '0 var(--space-5)' }}>
        These filters are already in the app but were added without a hair/beard type, so they are not counted in the totals above. Mark each one as {isBeard ? 'a beard or a moustache' : 'a hairstyle'} to manage it here; nothing else about it changes.
      </p>
      <DataTable
        caption="Filters with no type"
        rows={list.data?.items}
        loading={list.loading}
        error={list.error}
        onRetry={list.reload}
        emptyTitle="Every filter has a type"
        emptyText=""
        columns={[
          { key: 'thumb', header: 'Preview', render: (i) => (i.thumbnail_url ? <img className="thumb" src={i.thumbnail_url} alt="" loading="lazy" /> : <div className="thumb" aria-label="No thumbnail" />) },
          { key: 'name', header: 'Name', render: (i) => <><strong>{i.name}</strong><div className="muted">{i.category_name}</div></> },
          { key: 'type', header: 'Type', render: (i) => <span title={typeBadge(i).title}><Badge tone={typeBadge(i).tone}>{typeBadge(i).label}</Badge></span> },
          { key: 'is_active', header: 'Status', render: (i) => <span title={statusBadge(i).title}><Badge tone={statusBadge(i).tone}>{statusBadge(i).label}</Badge></span> },
          { key: 'created_at', header: 'Added', render: (i) => formatDate(i.created_at) },
          { key: 'actions', header: <span className="sr-only">Actions</span>, render: (i) => (
            <div className="actions">
              {isBeard ? (
                <>
                  <Button size="sm" onClick={() => classify(i, 'beard')} disabled={busy}>Mark as beard</Button>
                  <Button size="sm" onClick={() => classify(i, 'moustache')} disabled={busy}>Mark as moustache</Button>
                </>
              ) : (
                <Button size="sm" onClick={() => classify(i)} disabled={busy}>Mark as hairstyle</Button>
              )}
            </div>
          ) },
        ]}
      />
      {list.data && <Pagination page={page} pageSize={PAGE_SIZE} total={list.data.total} disabled={list.loading} onChange={setPage} />}
    </Card>
  )
}
