import { Badge } from '../ui/Badge.jsx'
import { Card } from '../ui/Card.jsx'
import DataTable from '../ui/DataTable.jsx'
import { beardStyleLabel } from '../../utils/styles.js'

// The looks that ship inside the Flutter app. They are part of the app download (not database records), so they are listed for
// information only: to change one, a new app release is needed.
export default function BuiltInLooks({ section, bundled }) {
  const items = bundled.items.filter((i) => i.kind === section.kind)
  if (!items.length) return null
  const isBeard = section.kind === 'beard'
  return (
    <Card title={`Built into the app (${items.length})`} flush>
      <p className="muted" style={{ padding: '0 var(--space-5)' }}>
        These {section.title.toLowerCase()} come with every copy of the Flutter app (version {bundled.app_version}) and always work offline. They are not stored in the database, so they cannot be edited or unpublished here.
      </p>
      <DataTable
        caption={`${section.title} built into the app`}
        rows={items}
        columns={[
          { key: 'name', header: 'Name', render: (i) => <strong>{i.name}</strong> },
          ...(isBeard ? [{ key: 'style', header: 'Category', render: (i) => <Badge tone={i.style === 'moustache' ? 'warning' : 'info'}>{beardStyleLabel(i.style)}</Badge> }] : []),
          { key: 'formats', header: 'Included as', render: (i) => <>{i.has_2d && <Badge tone="neutral">2D picture</Badge>} {i.has_3d && <Badge tone="info">3D model</Badge>}</> },
          { key: 'status', header: 'Status', render: () => <Badge tone="success">In the app</Badge> },
        ]}
      />
    </Card>
  )
}
