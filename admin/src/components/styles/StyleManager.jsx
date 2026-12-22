import { useEffect, useState } from 'react'
import MetricCard from '../dashboard/MetricCard.jsx'
import { Badge } from '../ui/Badge.jsx'
import Button from '../ui/Button.jsx'
import { Card, PageHeader } from '../ui/Card.jsx'
import DataTable from '../ui/DataTable.jsx'
import Pagination from '../ui/Pagination.jsx'
import { StatSkeleton } from '../ui/Skeleton.jsx'
import { ErrorState, Notice } from '../ui/States.jsx'
import { useAction } from '../../hooks/useAction.js'
import { bundledFiltersService } from '../../services/stylesService.js'
import { useResource } from '../../hooks/useResource.js'
import { formatDate } from '../../utils/format.js'
import { typeBadge } from '../../utils/model3d.js'
import { PAGE_SIZE, withFilter } from '../../utils/query.js'
import { appFilterCards, attentionNotes, BEARD_STYLE_OPTIONS, beardStyleLabel, STATUS_OPTIONS, statusBadge, summaryCards, TYPE_OPTIONS } from '../../utils/styles.js'
import StyleDeleteDialog from './StyleDeleteDialog.jsx'
import StyleEditDialog from './StyleEditDialog.jsx'
import StylePreviewDialog from './StylePreviewDialog.jsx'
import StyleUploadDialog from './StyleUploadDialog.jsx'
import BuiltInLooks from './BuiltInLooks.jsx'
import UnclassifiedFilters from './UnclassifiedFilters.jsx'

// One management screen for one kind of look (hairstyles, or beards & moustaches). Everything shown is read from the database
// through the admin API: the counts, the list, the status. Nothing is stored in the browser or made up.
export default function StyleManager({ section, service }) {
  const isBeard = section.kind === 'beard'
  const [state, setState] = useState({ page: 1, q: '', status: '', style: '', provider: '' })
  const [search, setSearch] = useState('')
  const [uploading, setUploading] = useState(false)
  const [previewing, setPreviewing] = useState(null)
  const [editing, setEditing] = useState(null)
  const [deleting, setDeleting] = useState(null)
  const { run, busy } = useAction()

  // Debounce the search box so we do not query on every keystroke.
  useEffect(() => {
    const t = setTimeout(() => setState((s) => (s.q === search.trim() ? s : { ...s, q: search.trim(), page: 1 })), 300)
    return () => clearTimeout(t)
  }, [search])

  const summary = useResource((signal) => service.summary({ signal }), [])
  const list = useResource(
    (signal) => service.list({ page: state.page, page_size: PAGE_SIZE, q: state.q, status: state.status, style: state.style, provider: state.provider }, { signal }),
    [state.page, state.q, state.status, state.style, state.provider],
  )
  const bundled = useResource((signal) => bundledFiltersService.get({ signal }), [])
  const refresh = () => (summary.reload(), list.reload())
  const filtered = Boolean(state.q || state.status || state.style || state.provider)

  async function toggle(item) {
    const done = await run(() => (item.is_active ? service.unpublish(item.id) : service.publish(item.id)), item.is_active ? 'Moved back to draft' : 'Published')
    if (done) refresh()
  }

  const cards = summaryCards(summary.data, section)
  const notes = attentionNotes(summary.data)

  return (
    <>
      <PageHeader
        title={section.title}
        description={section.description}
        actions={<Button variant="primary" onClick={() => setUploading(true)} title="Upload a .glb model; it is saved as a draft">{section.uploadLabel}</Button>}
      />
      <div className="stack">
      {bundled.error && <Notice tone="warning">The list of looks built into the app could not be loaded, so the counts below show only the database catalogue. <Button size="sm" onClick={bundled.reload}>Retry</Button></Notice>}
      {summary.data?.app_filters && (bundled.data || bundled.error) && (
        <section aria-label="All filters in the app" className="stack">
          <h2>All filters in the app</h2>
          <div className="grid grid--metrics4">
            {appFilterCards(summary.data.app_filters, bundled.data).map((c) => <MetricCard key={c.key} icon={c.icon} tone={c.tone} label={c.label} value={c.value} hint={c.hint} />)}
          </div>
        </section>
      )}

      {summary.error ? (
        <ErrorState error={summary.error} onRetry={summary.reload} />
      ) : !summary.data ? (
        <StatSkeleton count={isBeard ? 5 : 3} />
      ) : (
        <>
          <div className="grid grid--metrics3">
            {cards.slice(0, 3).map((c) => <MetricCard key={c.key} icon={c.icon} tone={c.tone} label={c.label} value={c.value} hint={c.hint} />)}
          </div>
          {cards.length > 3 && (
            <div className="grid grid--2">
              {cards.slice(3).map((c) => <MetricCard key={c.key} icon={c.icon} tone={c.tone} label={c.label} value={c.value} hint={c.hint} />)}
            </div>
          )}
        </>
      )}

      {notes.map((n) => <Notice key={n} tone="warning">{n}</Notice>)}
      <Card flush>
        <div className="toolbar">
          <input className="input" type="search" placeholder={`Search ${section.title.toLowerCase()} by name`} aria-label={`Search ${section.title.toLowerCase()}`} value={search} onChange={(e) => setSearch(e.target.value)} maxLength={100} />
          {isBeard && (
            <select className="select" aria-label="Filter by category" value={state.style} onChange={(e) => setState(withFilter(state, 'style', e.target.value))}>
              <option value="">Beards and moustaches</option>
              {BEARD_STYLE_OPTIONS.map((o) => <option key={o.value} value={o.value}>{o.label}s</option>)}
            </select>
          )}
          <select className="select" aria-label="Filter by status" value={state.status} onChange={(e) => setState(withFilter(state, 'status', e.target.value))}>
            <option value="">All statuses</option>
            {STATUS_OPTIONS.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
          </select>
          <select className="select" aria-label="Filter by type" value={state.provider} onChange={(e) => setState(withFilter(state, 'provider', e.target.value))}>
            <option value="">All types</option>
            {TYPE_OPTIONS.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
          </select>
        </div>
        <DataTable
          caption={section.title}
          rows={list.data?.items}
          loading={list.loading}
          error={list.error}
          onRetry={list.reload}
          emptyTitle={filtered ? `No ${section.title.toLowerCase()} match` : section.emptyTitle}
          emptyText={filtered ? 'Try changing or clearing the search and filters.' : section.emptyText}
          columns={[
            { key: 'thumb', header: 'Preview', render: (i) => (i.thumbnail_url ? <img className="thumb" src={i.thumbnail_url} alt="" loading="lazy" /> : <div className="thumb" aria-label="No thumbnail" />) },
            { key: 'name', header: 'Name', render: (i) => <><strong>{i.name}</strong>{i.is_featured && <> <Badge tone="info">Featured</Badge></>}<div className="muted">{i.category_name}</div></> },
            ...(isBeard ? [{ key: 'style', header: 'Category', render: (i) => <Badge tone={i.style === 'moustache' ? 'warning' : 'info'}>{beardStyleLabel(i.style)}</Badge> }] : []),
            { key: 'type', header: 'Type', render: (i) => <span title={typeBadge(i).title}><Badge tone={typeBadge(i).tone}>{typeBadge(i).label}</Badge></span> },
            { key: 'photo', header: 'Preview photo', render: (i) => <Badge tone={i.has_human_photo ? 'success' : 'neutral'}>{i.has_human_photo ? 'Realistic photo' : 'Automatic'}</Badge> },
            { key: 'is_active', header: 'Status', render: (i) => <span title={statusBadge(i).title}><Badge tone={statusBadge(i).tone}>{statusBadge(i).label}</Badge></span> },
            { key: 'created_at', header: 'Added', render: (i) => formatDate(i.created_at) },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (i) => (
              <div className="actions">
                <Button size="sm" onClick={() => setPreviewing(i)}>Preview</Button>
                <Button size="sm" onClick={() => setEditing(i)}>Edit</Button>
                <Button size="sm" onClick={() => toggle(i)} disabled={busy}>{i.is_active ? 'Unpublish' : 'Publish'}</Button>
                <Button size="sm" variant="danger" onClick={() => setDeleting(i)}>Delete</Button>
              </div>
            ) },
          ]}
        />
        {list.data && <Pagination page={state.page} pageSize={PAGE_SIZE} total={list.data.total} disabled={list.loading} onChange={(page) => setState({ ...state, page })} />}
      </Card>

      {bundled.data && <BuiltInLooks section={section} bundled={bundled.data} />}

      {summary.data?.unclassified_filters > 0 && <UnclassifiedFilters section={section} service={service} onChanged={refresh} />}

      {uploading && <StyleUploadDialog section={section} service={service} onClose={() => setUploading(false)} onChanged={refresh} />}
      {previewing && <StylePreviewDialog item={previewing} section={section} service={service} onClose={() => setPreviewing(null)} onChanged={refresh} />}
      {editing && <StyleEditDialog item={editing} section={section} service={service} onClose={() => setEditing(null)} onChanged={refresh} />}
      {deleting && <StyleDeleteDialog item={deleting} section={section} service={service} onClose={() => setDeleting(null)} onDeleted={() => (setDeleting(null), refresh())} />}
      </div>
    </>
  )
}
