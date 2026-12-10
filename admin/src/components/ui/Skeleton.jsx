export function Skeleton({ width = '100%', height }) {
  return <div className="skeleton" style={{ width, height }} aria-hidden="true" />
}

export function TableSkeleton({ rows = 6, columns = 4 }) {
  return (
    <div role="status" aria-label="Loading" style={{ padding: 'var(--space-4) var(--space-5)' }}>
      {Array.from({ length: rows }, (_, r) => (
        <div key={r} className="row" style={{ marginBottom: 'var(--space-4)', flexWrap: 'nowrap' }}>
          {Array.from({ length: columns }, (_, c) => (
            <Skeleton key={c} width={c === 0 ? '30%' : '20%'} />
          ))}
        </div>
      ))}
    </div>
  )
}

export function StatSkeleton({ count = 4 }) {
  return (
    <div className="grid grid--stats" role="status" aria-label="Loading">
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className="card stat">
          <Skeleton width="50%" />
          <div style={{ marginTop: 12 }}>
            <Skeleton width="35%" height={28} />
          </div>
        </div>
      ))}
    </div>
  )
}
