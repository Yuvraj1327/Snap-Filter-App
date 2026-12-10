import { Badge } from './ui/Badge.jsx'
import { titleCase } from '../utils/format.js'

// Subscription status as stored by the backend, plus whether it is currently valid.
export function SubscriptionStatusBadge({ status, isValid }) {
  if (isValid) return <Badge tone="success">Valid</Badge>
  if (status === 'active') return <Badge tone="warning">Outside validity</Badge>
  return <Badge tone={status === 'cancelled' ? 'warning' : 'neutral'}>{titleCase(status)}</Badge>
}

// "store" subscriptions come from a verified Google Play / App Store purchase;
// "manual" ones were granted by an admin and are never presented as paid purchases.
export function SourceBadge({ source }) {
  return source === 'store' ? <Badge tone="info">Store purchase</Badge> : <Badge>Manual grant</Badge>
}
