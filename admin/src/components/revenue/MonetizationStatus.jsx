import { Link } from 'react-router-dom'

import { Badge } from '../ui/Badge.jsx'
import { Card } from '../ui/Card.jsx'
import { Notice } from '../ui/States.jsx'
import { formatNumber } from '../../utils/format.js'
import DetailTable from '../styles/DetailTable.jsx'

const yesNo = (ok) => <Badge tone={ok ? 'success' : 'warning'}>{ok ? 'Configured' : 'Not configured'}</Badge>

// The honest state of monetization: what is connected, what the figures are based on, and what is still missing for exact revenue.
export default function MonetizationStatus({ monetization: m }) {
  return (
    <Card title="Monetization status">
      <div className="stack">
        <Notice tone="warning">
          <strong>These figures are estimates, not money received.</strong> The system records no payment amounts. Revenue here is the sum of the
          reference prices of plans bought through a store purchase that Google Play or the App Store confirmed. Manual grants are never counted.
          Refunds, taxes, store fees and renewals are not reflected.
        </Notice>
        <DetailTable
          rows={[
            ['Google Play purchase verification', yesNo(m.google_play_verification)],
            ['App Store purchase verification', yesNo(m.app_store_verification)],
            ['Subscription plans', <>{formatNumber(m.plans_total)} ({formatNumber(m.plans_active)} active, {formatNumber(m.plans_with_store_product)} linked to a store product) <Link to="/subscriptions">Manage plans</Link></>],
            ['Store purchases recorded', formatNumber(m.store_transactions)],
            ['Manual grants (not revenue)', formatNumber(m.manual_grants)],
          ]}
        />
        {m.missing_integrations.length > 0 && (
          <div>
            <strong>Required backend integration</strong>
            <ul className="integration-list">
              {m.missing_integrations.map((i) => (
                <li key={i.code}><strong>{i.title}.</strong> {i.detail}</li>
              ))}
            </ul>
          </div>
        )}
      </div>
    </Card>
  )
}
