import { useState } from 'react'

import { BrandingSection, ContactLinksSection, MaintenanceSection, VersionSection } from '../../components/settings/AppSettingsSections.jsx'
import { ErrorState } from '../../components/ui/States.jsx'
import { Skeleton } from '../../components/ui/Skeleton.jsx'
import { useResource } from '../../hooks/useResource.js'
import { appConfigService } from '../../services/appConfigService.js'

export default function ApplicationSection() {
  const { data, error, reload } = useResource((signal) => appConfigService.getSettings({ signal }), [])
  const [saved, setSaved] = useState(null)
  const settings = saved ?? data
  if (error && !settings) return <ErrorState error={error} onRetry={reload} />
  if (!settings) return <div role="status" aria-label="Loading"><Skeleton height={200} /></div>
  const key = settings.updated_at
  return (
    <div className="stack">
      <BrandingSection key={`b-${key}`} settings={settings} onSaved={setSaved} />
      <ContactLinksSection key={`c-${key}`} settings={settings} onSaved={setSaved} />
      <MaintenanceSection key={`m-${key}`} settings={settings} onSaved={setSaved} />
      <VersionSection key={`v-${key}`} settings={settings} onSaved={setSaved} />
    </div>
  )
}
