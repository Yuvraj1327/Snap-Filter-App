import { errorMessage } from '../../utils/errors.js'
import Button from './Button.jsx'

export function EmptyState({ title, children }) {
  return (
    <div className="empty">
      <h3>{title}</h3>
      {children && <p>{children}</p>}
    </div>
  )
}

export function ErrorState({ error, onRetry }) {
  return (
    <div className="error-state" role="alert">
      <h3>Could not load this data</h3>
      <p>{errorMessage(error)}</p>
      {onRetry && <Button onClick={onRetry}>Try again</Button>}
    </div>
  )
}

export function Notice({ tone = 'info', children }) {
  return (
    <div className={`notice${tone === 'info' ? '' : ` notice--${tone}`}`} role={tone === 'danger' ? 'alert' : 'status'}>
      {children}
    </div>
  )
}
