import { useEffect, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'

import { ActiveBadge } from '../components/ui/Badge.jsx'
import Button from '../components/ui/Button.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import DataTable from '../components/ui/DataTable.jsx'
import { SelectField, TextAreaField, TextField } from '../components/ui/Form.jsx'
import { ConfirmDialog, Modal } from '../components/ui/Modal.jsx'
import { Notice } from '../components/ui/States.jsx'
import Pagination from '../components/ui/Pagination.jsx'
import { useAction } from '../hooks/useAction.js'
import { useResource } from '../hooks/useResource.js'
import { categoriesService } from '../services/categoriesService.js'
import { fieldErrors, isApiError } from '../utils/errors.js'
import { formatNumber } from '../utils/format.js'
import { boolFilter, PAGE_SIZE, withFilter } from '../utils/query.js'
import { validateCategory } from '../utils/validation.js'

function CategoryForm({ category, onClose, onSaved }) {
  const [values, setValues] = useState({
    name: category?.name ?? '',
    description: category?.description ?? '',
    sort_order: String(category?.sort_order ?? 0),
  })
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))

  async function submit(event) {
    event.preventDefault()
    const problems = validateCategory(values)
    setErrors(problems)
    if (Object.keys(problems).length) return
    const body = { name: values.name.trim(), description: values.description.trim() || null, sort_order: Number(values.sort_order) }
    const saved = await run(
      () => (category ? categoriesService.update(category.id, body) : categoriesService.create(body)),
      category ? 'Category saved' : 'Category created',
      { onError: (error) => setErrors(fieldErrors(error)) },
    )
    if (saved) onSaved()
  }

  return (
    <Modal title={category ? 'Edit category' : 'Add category'} onClose={onClose}>
      <form className="form" onSubmit={submit} noValidate>
        <TextField label="Name" value={values.name} onChange={set('name')} error={errors.name} maxLength={100} />
        <TextAreaField label="Description" value={values.description} onChange={set('description')} error={errors.description} />
        <TextField label="Sort order" type="number" value={values.sort_order} onChange={set('sort_order')} error={errors.sort_order} hint="Lower numbers appear first in the app." />
        <div className="form__actions">
          <Button onClick={onClose} disabled={busy}>
            Cancel
          </Button>
          <Button type="submit" variant="primary" loading={busy}>
            Save
          </Button>
        </div>
      </form>
    </Modal>
  )
}

export default function CategoriesPage() {
  const [state, setState] = useState({ page: 1, status: '' })
  const [params, setParams] = useSearchParams()
  const [editing, setEditing] = useState(params.get('new') === '1' ? 'new' : null) // null | 'new' | category (?new=1 comes from Quick Actions)
  const [deleting, setDeleting] = useState(null)
  const [blocked, setBlocked] = useState(null)
  const { run, busy } = useAction()
  useEffect(() => {
    if (params.get('new') === '1') setParams({}, { replace: true }) // consumed: a reload must not reopen it
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const { data, error, loading, reload } = useResource(
    (signal) => categoriesService.list({ page: state.page, page_size: PAGE_SIZE, is_active: boolFilter(state.status) }, { signal }),
    [state.page, state.status],
  )

  async function toggle(category) {
    const done = await run(() => (category.is_active ? categoriesService.disable(category.id) : categoriesService.enable(category.id)), category.is_active ? 'Category disabled' : 'Category enabled')
    if (done) reload()
  }

  async function confirmDelete() {
    const target = deleting
    try {
      await categoriesService.remove(target.id)
      setDeleting(null)
      reload()
    } catch (e) {
      setDeleting(null)
      // 409 category_not_empty: filters must be moved or deleted first.
      if (isApiError(e) && e.code === 'category_not_empty') setBlocked(target)
      else await run(() => Promise.reject(e))
    }
  }

  return (
    <>
      <PageHeader title="Categories" description="Group filters so customers can browse them." actions={<Button variant="primary" onClick={() => setEditing('new')}>Add category</Button>} />
      <Card flush>
        <div className="toolbar">
          <SelectField label="" value={state.status} onChange={(v) => setState(withFilter(state, 'status', v))} placeholder="All statuses" options={[{ value: 'true', label: 'Active' }, { value: 'false', label: 'Inactive' }]} aria-label="Filter by status" />
        </div>
        <DataTable
          caption="Categories"
          rows={data?.items}
          loading={loading}
          error={error}
          onRetry={reload}
          emptyTitle="No categories yet"
          emptyText="Add a category before creating filters."
          columns={[
            { key: 'name', header: 'Name', render: (c) => <strong>{c.name}</strong> },
            { key: 'description', header: 'Description', render: (c) => c.description || <span className="muted">—</span> },
            { key: 'filter_count', header: 'Filters', align: 'num', render: (c) => <Link to={`/filters?category_id=${c.id}`}>{formatNumber(c.filter_count)}</Link> },
            { key: 'sort_order', header: 'Order', align: 'num' },
            { key: 'is_active', header: 'Status', render: (c) => <ActiveBadge active={c.is_active} /> },
            {
              key: 'actions',
              header: <span className="sr-only">Actions</span>,
              render: (c) => (
                <div className="actions">
                  <Link className="btn btn--sm" to={`/filters?category_id=${c.id}`}>View filters</Link>
                  <Button size="sm" onClick={() => setEditing(c)}>Edit</Button>
                  <Button size="sm" onClick={() => toggle(c)} disabled={busy}>{c.is_active ? 'Disable' : 'Enable'}</Button>
                  <Button size="sm" variant="danger" onClick={() => setDeleting(c)}>Delete</Button>
                </div>
              ),
            },
          ]}
        />
        {data && <Pagination page={state.page} pageSize={PAGE_SIZE} total={data.total} disabled={loading} onChange={(page) => setState({ ...state, page })} />}
      </Card>

      {editing && <CategoryForm category={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={() => (setEditing(null), reload())} />}
      {deleting && (
        <ConfirmDialog title="Delete category?" onCancel={() => setDeleting(null)} onConfirm={confirmDelete}>
          <p>
            <strong>{deleting.name}</strong> will be permanently deleted. A category that still contains filters cannot be deleted.
          </p>
        </ConfirmDialog>
      )}
      {blocked && (
        <Modal title="Category still has filters" onClose={() => setBlocked(null)} footer={<Button onClick={() => setBlocked(null)}>Close</Button>}>
          <Notice tone="warning">
            <strong>{blocked.name}</strong> still contains filters. Move them to another category, or delete them, then try again.
          </Notice>
          <p style={{ marginTop: 12 }}>
            <Link to={`/filters?category_id=${blocked.id}`}>Open this category's filters</Link>
          </p>
        </Modal>
      )}
    </>
  )
}
