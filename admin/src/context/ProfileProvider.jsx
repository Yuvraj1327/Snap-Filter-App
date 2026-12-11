import { useEffect, useMemo, useState } from 'react'

import { useResource } from '../hooks/useResource.js'
import { accountService } from '../services/accountService.js'
import { useTheme } from './themeContext.js'
import { ProfileContext } from './profileContext.js'

export function ProfileProvider({ children }) {
  const profileResource = useResource((signal) => accountService.getProfile({ signal }), [])
  const prefsResource = useResource((signal) => accountService.getPreferences({ signal }), [])
  const [override, setOverride] = useState(null)
  const { setTheme } = useTheme()

  // The saved theme follows the admin to a new browser. Applied once, when it first arrives.
  const savedTheme = prefsResource.data?.theme
  useEffect(() => {
    if (savedTheme) setTheme(savedTheme)
  }, [savedTheme, setTheme])

  const value = useMemo(
    () => ({
      profile: profileResource.data,
      preferences: override ?? prefsResource.data,
      reload: profileResource.reload,
      setPreferences: setOverride,
    }),
    [profileResource.data, profileResource.reload, prefsResource.data, override],
  )
  return <ProfileContext.Provider value={value}>{children}</ProfileContext.Provider>
}
