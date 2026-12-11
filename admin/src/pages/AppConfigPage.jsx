import { useState } from 'react'
import { Link } from 'react-router-dom'

import { MaintenanceSection, VersionSection } from '../components/settings/AppSettingsSections.jsx'
import LanguagesSection from '../components/settings/LanguagesSection.jsx'
import { Badge } from '../components/ui/Badge.jsx'
import { Card, PageHeader } from '../components/ui/Card.jsx'
import { ErrorState } from '../components/ui/States.jsx'
import { Skeleton } from '../components/ui/Skeleton.jsx'
import Tabs from '../components/ui/Tabs.jsx'
import { useResource } from '../hooks/useResource.js'
import { appConfigService } from '../services/appConfigService.js'
import { formatDateTime } from '../utils/format.js'

const TABS = [
  { id: 'status', label: 'Overview' },
  { id: 'versions', label: 'Versions & updates' },
  { id: 'maintenance', label: 'Maintenance' },
  { id: 'languages', label: 'Languages' },
]

function Overview({ settings }) {
  return (
    <Card title="Current configuration">
      <dl className="dl">
        <dt className="muted">App name</dt>
        <dd>{settings.app_name}</dd>
        <dt className="muted">Maintenance mode</dt>
        <dd><Badge tone={settings.maintenance_mode ? 'warning' : 'success'}>{settings.maintenance_mode ? 'ON' : 'Off'}</Badge></dd>
        <dt className="muted">Forced update</dt>
        <dd><Badge tone={settings.force_update ? 'warning' : 'neutral'}>{settings.force_update ? 'ON' : 'Off'}</Badge></dd>
        <dt className="muted">Android</dt>
        <dd>min {settings.min_supported_version_android ?? '—'} · latest {settings.latest_version_android ?? '—'}</dd>
        <dt className="muted">iOS</dt>
        <dd>min {settings.min_supported_version_ios ?? '—'} · latest {settings.latest_version_ios ?? '—'}</dd>
        <dt className="muted">Last changed</dt>
        <dd>{formatDateTime(settings.updated_at)}</dd>
      </dl>
      <p className="muted" style={{ marginTop: 16 }}>
        The app name, logo, support email, links and legal URLs are edited in <Link to="/settings?tab=application">Settings → Application</Link>.
      </p>
    </Card>
  )
}

// Versions, maintenance and languages. The same sections also appear under Settings → Application.
export default function AppConfigPage() {
  const [tab, setTab] = useState('status')
  const { data, error, reload } = useResource((signal) => appConfigService.getSettings({ signal }), [])
  const [saved, setSaved] = useState(null)
  const settings = saved ?? data

  return (
    <div className="stack">
      <PageHeader title="App Configuration" description="Control what the customer app does: maintenance, supported versions and languages." />
      <Tabs label="App configuration sections" tabs={TABS} value={tab} onChange={setTab} />
      {tab === 'languages' ? (
        <LanguagesSection />
      ) : error && !settings ? (
        <ErrorState error={error} onRetry={reload} />
      ) : !settings ? (
        <div role="status" aria-label="Loading"><Skeleton height={160} /></div>
      ) : (
        <>
          {tab === 'status' && <Overview settings={settings} />}
          {tab === 'versions' && <VersionSection key={settings.updated_at} settings={settings} onSaved={setSaved} />}
          {tab === 'maintenance' && <MaintenanceSection key={settings.updated_at} settings={settings} onSaved={setSaved} />}
        </>
      )}
    </div>
  )
}

