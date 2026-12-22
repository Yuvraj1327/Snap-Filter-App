import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'

import AutoFilterUpload from '../components/AutoFilterUpload.jsx'
import Model3dUpload from '../components/Model3dUpload.jsx'
import FilterAssetManager from '../components/FilterAssetManager.jsx'
import { ActiveBadge, Badge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { Field, SelectField, TextAreaField, TextField } from '../components/ui/Form.jsx'
import { ConfirmDialog, Modal } from '../components/ui/Modal.jsx'
import Pagination from '../components/ui/Pagination.jsx'
import { Notice } from '../components/ui/States.jsx'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { listAllCategories } from '../services/categoriesService.js'
import { filtersService, saveFilterWithFiles } from '../services/filtersService.js'
import { placementBadge } from '../utils/autoFilter.js'
import { isModelFilter, modelSummary, typeBadge } from '../utils/model3d.js'
import { errorMessage, fieldErrors } from '../utils/errors.js'
import { boolFilter, PAGE_SIZE, withFilter } from '../utils/query.js'
import { validateFilter } from '../utils/validation.js'
import { useToast } from '../components/ui/toastContext.js'

const FILE_SLOTS = [
  { kind: 'thumbnail', label: 'Thumbnail', accept: 'image/*', pathKey: 'thumbnail_path', hint: 'Shown in the filter list. Required before the filter can be enabled.' },
  { kind: 'asset', label: 'AR asset', accept: undefined, pathKey: 'asset_path', hint: 'Stored exactly as uploaded. Required before the filter can be enabled.' },
  { kind: 'preview', label: 'Preview (optional)', accept: 'image/*,video/*', pathKey: 'preview_path', hint: 'Optional larger preview.' },
]

const shortPath = (path) => (path ? path.split('/').pop() : null)

function FilterForm({ filter: initial, categories, onClose, onSaved }) {
  const toast = useToast()
  const [filter, setFilter] = useState(initial) // becomes the saved row if an upload fails, so retry does not duplicate
  const [values, setValues] = useState({
    name: initial?.name ?? '',
    description: initial?.description ?? '',
    category_id: initial?.category_id ?? '',
    sort_order: String(initial?.sort_order ?? 0),
  })
  const [files, setFiles] = useState({})
  const [errors, setErrors] = useState({})
  const [busy, setBusy] = useState(false)
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateFilter(values)
    setErrors(problems)
    if (Object.keys(problems).length) return
    const body = {
      name: values.name.trim(),
      description: values.description.trim() || null,
      category_id: values.category_id,
      sort_order: Number(values.sort_order),
    }
    setBusy(true)
    try {
      const result = await saveFilterWithFiles({ id: filter?.id, body, files })
      setFilter(result.filter)
      if (result.failures.length === 0) {
        toast.success(initial ? 'Filter saved' : 'Filter created (inactive until enabled)')
        onSaved()
        return
      }
      // Saved, but some files failed: keep the dialog open on the saved filter so they can be retried.
      setFiles(Object.fromEntries(result.failures.map((f) => [f.kind, files[f.kind]])))
      toast.error(`Filter saved, but ${result.failures.map((f) => f.kind).join(', ')} could not be uploaded: ${errorMessage(result.failures[0].error)}`)
    } catch (error) {
      setErrors(fieldErrors(error))
      toast.error(errorMessage(error))
    } finally {
      setBusy(false)
    }
  }

  return (
    <Modal title={filter ? 'Edit filter' : 'Add filter'} onClose={busy ? () => {} : onClose} wide>
      <form className="form" onSubmit={submit} noValidate>
        <div className="form__grid">
          <TextField label="Name" value={values.name} onChange={set('name')} error={errors.name} maxLength={100} />
          <SelectField label="Category" value={values.category_id} onChange={set('category_id')} error={errors.category_id} placeholder="Choose a category" options={categories.map((c) => ({ value: c.id, label: c.is_active ? c.name : `${c.name} (inactive)` }))} />
        </div>
        <TextAreaField label="Description" value={values.description} onChange={set('description')} error={errors.description} />
        <TextField label="Sort order" type="number" value={values.sort_order} onChange={set('sort_order')} error={errors.sort_order} hint="Lower numbers appear first within the category." />

        <Notice tone="warning">
          The app draws the AR asset as a 2D picture on the face, so upload a PNG or WebP with a transparent background, cropped tightly around the item and facing front. Where it sits follows the words in the category and filter name (beard, glasses; anything else is treated as hair). The file is stored exactly as uploaded and is not validated here; other formats cannot be drawn by the app.
        </Notice>

        <div className="form__grid">
          {FILE_SLOTS.map((slot) => (
            <Field key={slot.kind} label={slot.label} hint={slot.hint} error={errors[slot.pathKey]}>
              {(a11y) => (
                <>
                  <input className="input" type="file" accept={slot.accept} onChange={(e) => setFiles((f) => ({ ...f, [slot.kind]: e.target.files?.[0] }))} {...a11y} />
                  <span className="muted">
                    {filter?.[slot.pathKey] ? <>Current: <code>{shortPath(filter[slot.pathKey])}</code>{files[slot.kind] ? ' → will be replaced' : ''}</> : 'Nothing uploaded yet'}
                  </span>
                </>
              )}
            </Field>
          ))}
        </div>
        {filter?.asset_path && (
          <p className="muted">
            Asset path: <code>{filter.asset_path}</code>
          </p>
        )}
        {!filter && <p className="muted">New filters are created inactive. Enable one from the list once its asset and thumbnail are uploaded.</p>}

        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>
            Cancel
          </Button>
          <Button type="submit" variant="primary" loading={busy}>
            {filter ? 'Save' : 'Create filter'}
          </Button>
        </div>
      </form>
    </Modal>
  )
}

export default function FiltersPage() {
  const [params, setParams] = useSearchParams()
  const [state, setState] = useState({ page: 1, q: (params.get('q') ?? '').slice(0, 100), category_id: params.get('category_id') ?? '', status: '', files: params.get('files') ?? '' })
  const [search, setSearch] = useState((params.get('q') ?? '').slice(0, 100))
  const [editing, setEditing] = useState(params.get('new') === '1' ? 'new' : null) // null | 'new' | filter (?new=1 comes from Quick Actions)
  const [deleting, setDeleting] = useState(null)
  const [managing, setManaging] = useState(null)
  const [uploading, setUploading] = useState(false)
  const [uploading3d, setUploading3d] = useState(false)
  const { run, busy } = useAction()

  useEffect(() => {
    if (params.get('new') === '1') {
      const next = new URLSearchParams(params)
      next.delete('new')
      setParams(next, { replace: true })
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  // Debounce the search box so we do not query on every keystroke.
  useEffect(() => {
    const t = setTimeout(() => setState((s) => (s.q === search.trim() ? s : { ...s, q: search.trim(), page: 1 })), 300)
    return () => clearTimeout(t)
  }, [search])

  const categories = useResource((signal) => listAllCategories({ signal }), [])
  const { data, error, loading, reload } = useResource(
    (signal) =>
      filtersService.list(
        { page: state.page, page_size: PAGE_SIZE, q: state.q, category_id: state.category_id, is_active: boolFilter(state.status), missing_files: state.files === 'missing' ? true : undefined },
        { signal },
      ),
    [state.page, state.q, state.category_id, state.status, state.files],
  )
  // How many filters still lack a file: a real count from the backend, not an estimate.
  const incomplete = useResource((signal) => filtersService.list({ page: 1, page_size: 1, missing_files: true }, { signal }), [])

  function changeCategory(value) {
    setState(withFilter(state, 'category_id', value))
    setParams(value ? { category_id: value } : {}, { replace: true })
  }

  async function toggle(filter) {
    const done = await run(() => (filter.is_active ? filtersService.disable(filter.id) : filtersService.enable(filter.id)), filter.is_active ? 'Filter disabled' : 'Filter enabled')
    if (done) reload()
  }

  async function confirmDelete() {
    const done = await run(() => filtersService.remove(deleting.id), 'Filter deleted')
    if (done !== undefined) {
      setDeleting(null)
      reload()
    }
  }

  const categoryList = categories.data ?? []

  return (
    <>
      <PageHeader
        title="Filter Management"
        description="Upload a 3D model (.glb) or a flat 2D picture and publish it: the system checks it and aligns it to the face automatically."
        actions={
          <div className="row">
            <Button onClick={() => setEditing('new')} disabled={categoryList.length === 0} title="Create a filter record and upload its files yourself">Add manually</Button>
            <Button onClick={() => setUploading(true)} title="A flat picture drawn over the face (2D, not a 3D model)">Upload 2D picture</Button>
            <Button variant="primary" onClick={() => setUploading3d(true)} title="A real 3D hairstyle or beard (.glb) rendered on the phone">Upload 3D model</Button>
          </div>
        }
      />
      {categories.data && categoryList.length === 0 && <Notice tone="warning">Create a category first: every filter belongs to one.</Notice>}
      {incomplete.data?.total > 0 && (
        <Notice tone="warning">
          {incomplete.data.total} filter(s) are missing an asset, thumbnail or preview.{' '}
          {state.files !== 'missing' && <button type="button" className="btn btn--ghost btn--sm" onClick={() => setState(withFilter(state, 'files', 'missing'))}>Show them</button>}
        </Notice>
      )}
      <Card flush>
        <div className="toolbar">
          <input className="input" type="search" placeholder="Search filters by name" aria-label="Search filters" value={search} onChange={(e) => setSearch(e.target.value)} maxLength={100} />
          <select className="select" aria-label="Filter by category" value={state.category_id} onChange={(e) => changeCategory(e.target.value)}>
            <option value="">All categories</option>
            {categoryList.map((c) => (
              <option key={c.id} value={c.id}>{c.name}</option>
            ))}
          </select>
          <select className="select" aria-label="Filter by files" value={state.files} onChange={(e) => setState(withFilter(state, 'files', e.target.value))}>
            <option value="">All files</option>
            <option value="missing">Missing files</option>
          </select>
          <select className="select" aria-label="Filter by status" value={state.status} onChange={(e) => setState(withFilter(state, 'status', e.target.value))}>
            <option value="">All statuses</option>
            <option value="true">Active</option>
            <option value="false">Inactive</option>
          </select>
        </div>
        <DataTable
          caption="Filters"
          rows={data?.items}
          loading={loading}
          error={error}
          onRetry={reload}
          emptyTitle={state.q || state.category_id || state.status || state.files ? 'No filters match' : 'No filters yet'}
          emptyText={state.q || state.category_id || state.status || state.files ? 'Try changing or clearing the search and filters.' : 'Add the first filter to get started.'}
          columns={[
            { key: 'thumb', header: 'Preview', render: (f) => (f.thumbnail_url ? <img className="thumb" src={f.thumbnail_url} alt="" loading="lazy" /> : <div className="thumb" aria-label="No thumbnail" />) },
            { key: 'name', header: 'Name', render: (f) => <><strong>{f.name}</strong>{f.is_featured && <> <Badge tone="info">Featured</Badge></>}{placementBadge(f) && <> <span title={placementBadge(f).title}><Badge tone={placementBadge(f).tone}>{placementBadge(f).label}</Badge></span></>}</> },
            { key: 'type', header: 'Type', render: (f) => <span title={typeBadge(f).title}><Badge tone={typeBadge(f).tone}>{typeBadge(f).label}</Badge></span> },
            { key: 'category_name', header: 'Category' },
            { key: 'assets', header: 'Files', render: (f) => (
              <div className="row" style={{ gap: 4 }}>
                <Badge tone={f.asset_path ? 'success' : 'warning'}>{f.asset_path ? (isModelFilter(f) ? '3D model' : 'Asset') : 'No asset'}</Badge>
                {isModelFilter(f) && modelSummary(f).status !== 'ok' && <Badge tone={modelSummary(f).status === 'invalid' ? 'danger' : 'warning'}>{modelSummary(f).status === 'needs_review' ? 'Needs review' : 'Model problem'}</Badge>}
                <Badge tone={f.thumbnail_path ? 'success' : 'warning'}>{f.thumbnail_path ? 'Thumbnail' : 'No thumbnail'}</Badge>
                <Badge tone={f.preview_path ? 'success' : 'neutral'}>{f.preview_path ? 'Preview' : 'No preview'}</Badge>
              </div>
            ) },
            { key: 'is_active', header: 'Status', render: (f) => <ActiveBadge active={f.is_active} /> },
            { key: 'actions', header: <span className="sr-only">Actions</span>, render: (f) => (
              <div className="actions">
                <Button size="sm" onClick={() => setEditing(f)}>Edit</Button>
                <Button size="sm" onClick={() => setManaging(f)}>Files</Button>
                <Button size="sm" onClick={() => toggle(f)} disabled={busy}>{f.is_active ? 'Disable' : 'Enable'}</Button>
                <Button size="sm" variant="danger" onClick={() => setDeleting(f)}>Delete</Button>
              </div>
            ) },
          ]}
        />
        {data && <Pagination page={state.page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={(page) => setState({ ...state, page })} />}
      </Card>

      {uploading3d && <Model3dUpload onClose={() => setUploading3d(false)} onChanged={() => (reload(), incomplete.reload(), categories.reload())} />}
      {uploading && <AutoFilterUpload onClose={() => setUploading(false)} onChanged={() => (reload(), incomplete.reload(), categories.reload())} />}
      {editing && <FilterForm filter={editing === 'new' ? null : editing} categories={categoryList} onClose={() => setEditing(null)} onSaved={() => (setEditing(null), reload())} />}
      {managing && <FilterAssetManager filter={managing} onClose={() => setManaging(null)} onChanged={() => (reload(), incomplete.reload())} />}
      {deleting && (
        <ConfirmDialog title="Delete filter?" onCancel={() => setDeleting(null)} onConfirm={confirmDelete} busy={busy}>
          <p>
            <strong>{deleting.name}</strong> and its uploaded files (asset, thumbnail, preview) will be permanently deleted. This cannot be undone.
            {deleting.is_active && ' The filter is currently active and will disappear from the app.'}
          </p>
        </ConfirmDialog>
      )}
    </>
  )
}
