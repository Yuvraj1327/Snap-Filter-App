// Centralised, build-time configuration (Vite exposes only VITE_* variables).
//
// Everything here is bundled into the browser and is therefore PUBLIC.
// Only the Supabase ANON key may be used. NEVER add the service-role key.

// `import.meta.env` is undefined when this module is loaded by `node --test`.
const raw = import.meta.env ?? {}

export const env = Object.freeze({
  appEnv: raw.VITE_APP_ENV ?? 'dev',
  // FastAPI base URL without the /api/v1 suffix and without a trailing slash.
  apiBaseUrl: (raw.VITE_API_BASE_URL ?? '').replace(/\/+$/, ''),
  apiVersionPrefix: '/api/v1',
  supabaseUrl: (raw.VITE_SUPABASE_URL ?? '').replace(/\/+$/, ''),
  supabaseAnonKey: raw.VITE_SUPABASE_ANON_KEY ?? '',
})

export const missingEnvKeys = [
  ['VITE_API_BASE_URL', env.apiBaseUrl],
  ['VITE_SUPABASE_URL', env.supabaseUrl],
  ['VITE_SUPABASE_ANON_KEY', env.supabaseAnonKey],
]
  .filter(([, value]) => !value)
  .map(([key]) => key)
