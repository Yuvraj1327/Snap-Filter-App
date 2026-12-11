import { useEffect, useSyncExternalStore } from 'react'

import { api } from '../services/apiClient.js'
import { createAuthController } from '../services/authController.js'
import { sessionStore } from '../services/sessionStore.js'
import { supabaseAuth } from '../services/supabaseAuth.js'
import { AuthContext } from './authContext.js'

// One controller for the whole app; it also wires the token / 401 / 403 hooks into `api`.
const controller = createAuthController({ auth: supabaseAuth, api, store: sessionStore })

export function AuthProvider({ children }) {
  const state = useSyncExternalStore(controller.subscribe, controller.getState)

  useEffect(() => {
    controller.init()
  }, [])

  const value = {
    ...state,
    login: controller.login,
    logout: controller.logout,
    getAccessToken: controller.getAccessToken,
  }
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}
