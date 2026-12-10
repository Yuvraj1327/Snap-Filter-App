import { EmptyState, ErrorState } from './States.jsx'
import { TableSkeleton } from './Skeleton.jsx'

// columns: [{ key, header, render?(row), align?: 'num' }]
// Shows a skeleton while loading the first page, an error state, or an empty state.
export default function DataTable({ columns, rows, loading, error, onRetry, emptyTitle = 'Nothing here yet', emptyText, rowKey = (r) => r.id, caption }) {
  if (error) return <ErrorState error={error} onRetry={onRetry} />
  if (loading && !rows) return <TableSkeleton columns={Math.min(columns.length, 5)} />
  if (!rows || rows.length === 0) return <EmptyState title={emptyTitle}>{emptyText}</EmptyState>
  return (
    <div className="table-wrap" style={loading ? { opacity: 0.6 } : undefined} aria-busy={loading || undefined}>
      <table className="table">
        {caption && <caption className="sr-only">{caption}</caption>}
        <thead>
          <tr>
            {columns.map((c) => (
              <th key={c.key} scope="col" className={c.align === 'num' ? 'num' : undefined}>
                {c.header}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => (
            <tr key={rowKey(row)}>
              {columns.map((c) => (
                <td key={c.key} className={c.align === 'num' ? 'num' : undefined}>
                  {c.render ? c.render(row) : row[c.key]}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}
