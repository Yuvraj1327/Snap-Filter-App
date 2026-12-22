import { useState } from 'react'

import { Badge } from '../ui/Badge.jsx'
import Button from '../ui/Button.jsx'
import { Modal } from '../ui/Modal.jsx'
import { Notice } from '../ui/States.jsx'
import { useAction } from '../../hooks/useAction.js'
import { formatDateTime } from '../../utils/format.js'
import { formatBytes, modelSummary, typeBadge } from '../../utils/model3d.js'
import { beardStyleLabel, publishCheck, statusBadge } from '../../utils/styles.js'
import DetailTable from './DetailTable.jsx'

// What the item looks like to customers, what the automatic check found, and Publish / Unpublish. Used to look at an item
// BEFORE publishing it, and afterwards to check it.
export default function StylePreviewDialog({ item: initial, section, service, onClose, onChanged }) {
  const { run, busy } = useAction()
  const [item, setItem] = useState(initial)
  const isBeard = section.kind === 'beard'
  const model = item.provider === 'custom_3d'
  const summary = modelSummary(item)
  const check = publishCheck(item)
  const status = statusBadge(item)
  const type = typeBadge(item)

  async function toggle() {
    const next = await run(() => (item.is_active ? service.unpublish(item.id) : service.publish(item.id)), item.is_active ? 'Moved back to draft' : 'Published')
    if (next) {
      setItem(next)
      onChanged()
    }
  }

  return (
    <Modal
      title={`Preview: ${item.name}`}
      wide
      onClose={busy ? () => {} : onClose}
      footer={
        <>
          <Button onClick={onClose} disabled={busy}>Close</Button>
          <Button variant="primary" onClick={toggle} loading={busy} disabled={!item.is_active && !check.ok} title={!item.is_active ? (check.reason ?? undefined) : undefined}>
            {item.is_active ? 'Unpublish' : 'Publish'}
          </Button>
        </>
      }
    >
      <div className="stack">
        {!item.is_active && check.reason && <Notice tone="warning">{check.reason}</Notice>}
        {!item.is_active && check.ok && check.warnings.map((w) => <Notice key={w} tone="warning">{w}</Notice>)}
        {item.is_active && !item.live && <Notice tone="warning">It is published, but its category ({item.category_name}) is disabled, so customers cannot see it. Enable the category in Categories.</Notice>}
        {model && summary.problems.map((p) => <Notice key={p} tone="danger">{p}</Notice>)}
        <div className="style-preview">
          <div className="stack">
            {item.preview_url ? <img className="portrait" src={item.preview_url} alt={`Preview of ${item.name}`} /> : <div className="portrait" role="img" aria-label="No preview" />}
            <p className="muted">
              {item.has_human_photo ? 'The realistic preview photo customers see.' : 'No realistic photo yet: this is the automatic drawing. The live effect is always the 3D model.'}
            </p>
          </div>
          <div className="stack">
            <p>
              <Badge tone={status.tone}>{status.label}</Badge> <span title={type.title}><Badge tone={type.tone}>{type.label}</Badge></span>
              {isBeard && <> <Badge tone="neutral">{beardStyleLabel(item.style)}</Badge></>}
            </p>
            <DetailTable
              rows={[
                ['Name', item.name],
                ['Category', item.category_name],
                ['Description', item.description || '—'],
                ['Sort order', item.sort_order],
                ['Created', formatDateTime(item.created_at)],
                ['Updated', formatDateTime(item.updated_at)],
                ...(model ? [['Model file', formatBytes(item.model_bytes)], ...summary.rows.filter(([label]) => ['Triangles', 'Materials / textures', 'Size (W x H x D)'].includes(label))] : []),
              ]}
            />
          </div>
        </div>
      </div>
    </Modal>
  )
}
