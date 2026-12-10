import { formatNumber, pageCount } from '../../utils/format.js'
import Button from './Button.jsx'

export default function Pagination({ page, pageSize, total, onChange, disabled }) {
  const pages = pageCount(total, pageSize)
  if (!total) return null
  const from = (page - 1) * pageSize + 1
  const to = Math.min(page * pageSize, total)
  return (
    <nav className="pagination" aria-label="Pagination">
      <span className="muted">
        {formatNumber(from)}–{formatNumber(to)} of {formatNumber(total)}
      </span>
      <div className="row">
        <Button size="sm" onClick={() => onChange(page - 1)} disabled={disabled || page <= 1}>
          Previous
        </Button>
        <span>
          Page {page} of {pages}
        </span>
        <Button size="sm" onClick={() => onChange(page + 1)} disabled={disabled || page >= pages}>
          Next
        </Button>
      </div>
    </nav>
  )
}
