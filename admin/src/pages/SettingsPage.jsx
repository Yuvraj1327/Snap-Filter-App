import { useSearchParams } from 'react-router-dom'

import { PageHeader } from '../components/ui/Card.jsx'
import Tabs from '../components/ui/Tabs.jsx'
import { env } from '../config/env.js'

import AppearanceSection from './settings/AppearanceSection.jsx'
import ApplicationSection from './settings/ApplicationSection.jsx'
import NotificationsSection from './settings/NotificationsSection.jsx'
import ProfileSection from './settings/ProfileSection.jsx'
import SecuritySection from './settings/SecuritySection.jsx'

const sections = {
  profile: ProfileSection,
  appearance: AppearanceSection,
  notifications: NotificationsSection,
  application: ApplicationSection,
  security: SecuritySection,
}

const SETTINGS_TABS = [
  { id: 'profile', label: 'Admin Profile' },
  { id: 'appearance', label: 'Appearance' },
  { id: 'notifications', label: 'Notifications' },
  { id: 'application', label: 'Application' },
  { id: 'security', label: 'Security' },
]

export default function SettingsPage() {
  const [params, setParams] = useSearchParams()
  const requested = params.get('tab')
  const tab = SETTINGS_TABS.some((t) => t.id === requested) ? requested : 'profile'
  const Section = sections[tab]
  return (
    <div className="stack">
      <PageHeader title="Settings" description={`Environment: ${env.appEnv}`} />
      <Tabs label="Settings sections" tabs={SETTINGS_TABS} value={tab} onChange={(id) => setParams({ tab: id }, { replace: true })} />
      <Section />
    </div>
  )
}
