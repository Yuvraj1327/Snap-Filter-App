import { Navigate, Outlet, useLocation } from 'react-router-dom'

import { useAuth } from '../context/authContext.js'
import { guardDecision } from './guard.js'
import { Skeleton } from './ui/Skeleton.jsx'

// Everything under this route needs a verified admin. The backend re-checks every request;
// this only decides what to render.
export default function ProtectedRoute() {
  const { status } = useAuth()
  const location = useLocation()

  const decision = guardDecision(status)

  if (decision === 'wait') {
    return (
      <div style={{ padding: 32 }} role="status" aria-label="Loading">
        <Skeleton width="30%" height={24} />
      </div>
    )
  }
  if (decision === 'login') return <Navigate to="/login" replace state={{ from: location.pathname + location.search }} />
  return <Outlet />
}
