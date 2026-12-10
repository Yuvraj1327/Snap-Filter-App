import { Link } from 'react-router-dom'

import { EmptyState } from '../components/ui/States.jsx'

export default function NotFoundPage() {
  return (
    <EmptyState title="Page not found">
      <Link to="/">Back to the dashboard</Link>
    </EmptyState>
  )
}
