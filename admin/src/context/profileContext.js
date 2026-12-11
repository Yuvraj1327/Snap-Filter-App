import { createContext, useContext } from 'react'

// The signed-in admin's own profile (display name, picture) and saved preferences, loaded
// once by the layout so the top bar, Settings and the dashboard stay in step.
export const ProfileContext = createContext({ profile: null, preferences: null, reload: () => {}, setPreferences: () => {} })

export function useProfile() {
  return useContext(ProfileContext)
}
