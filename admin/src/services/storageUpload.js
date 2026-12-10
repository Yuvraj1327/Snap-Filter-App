// Uploads a file straight to Supabase Storage through a one-time signed URL that
// FastAPI issued. No Supabase credential beyond the public anon key is involved,
// and the URL's own token is what authorises the write.

import { env } from '../config/env.js'
import { ApiError } from '../utils/errors.js'

export async function putToSignedUrl(uploadUrl, file, { fetchImpl, anonKey = env.supabaseAnonKey } = {}) {
  const doFetch = fetchImpl ?? globalThis.fetch
  const form = new FormData()
  form.append('cacheControl', '3600')
  form.append('file', file)
  let response
  try {
    response = await doFetch(uploadUrl, {
      method: 'PUT',
      headers: { ...(anonKey && { apikey: anonKey }), 'x-upsert': 'false' },
      body: form,
    })
  } catch {
    throw ApiError.network()
  }
  if (!response.ok) {
    throw new ApiError({
      code: 'upload_failed',
      message: 'The file could not be uploaded to storage. Please try again.',
      status: response.status,
    })
  }
}
