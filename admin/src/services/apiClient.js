// The only place the admin panel talks to the FastAPI backend.
// Feature services (filters, users, ...) are built on top of `api`.
//
// Responsibilities: base URL, Bearer token, query strings, JSON bodies, the
// backend error envelope, and the 401 / 403 policy (see `createApiClient`).

import { env } from '../config/env.js'
import { ApiError } from '../utils/errors.js'

// Builds `?a=1&b=2`, skipping undefined / null / '' so callers can pass form state as-is.
export function buildQuery(params = {}) {
  const search = new URLSearchParams()
  for (const [key, value] of Object.entries(params)) {
    if (value === undefined || value === null || value === '') continue
    search.append(key, String(value))
  }
  const text = search.toString()
  return text ? `?${text}` : ''
}

/**
 * @param {object} options
 * @param {string} options.baseUrl     e.g. http://localhost:8000/api/v1
 * @param {typeof fetch} [options.fetchImpl]
 *
 * `configure` can also replace `baseUrl` (used by the integration tests).
 * Hooks (set through `configure`), all optional:
 *  - getAccessToken(): Promise<string|null>   token for the Authorization header
 *  - refreshSession(): Promise<boolean>       called once after a 401; true = retry
 *  - onUnauthorized(error)                    refresh failed / second 401: session is over
 *  - onForbidden(error)                       403: the account is not (or no longer) an admin
 */
export function createApiClient({ baseUrl: initialBaseUrl, fetchImpl }) {
  let baseUrl = initialBaseUrl
  const hooks = {
    getAccessToken: async () => null,
    refreshSession: async () => false,
    onUnauthorized: () => {},
    onForbidden: () => {},
  }

  function configure({ baseUrl: nextBaseUrl, ...next }) {
    if (nextBaseUrl !== undefined) baseUrl = nextBaseUrl
    Object.assign(hooks, next)
  }

  async function send(path, { method, query, body, headers, signal }, token) {
    const doFetch = fetchImpl ?? globalThis.fetch
    // A File/Blob is sent as it is (the automatic filter upload); anything else is JSON.
    const raw = typeof Blob !== 'undefined' && body instanceof Blob
    let response
    try {
      response = await doFetch(`${baseUrl}${path}${buildQuery(query)}`, {
        method,
        signal,
        headers: {
          Accept: 'application/json',
          ...(body !== undefined && { 'Content-Type': raw ? body.type || 'application/octet-stream' : 'application/json' }),
          ...(token && { Authorization: `Bearer ${token}` }),
          ...headers,
        },
        body: body === undefined ? undefined : raw ? body : JSON.stringify(body),
      })
    } catch (cause) {
      if (cause?.name === 'AbortError') throw cause
      throw ApiError.network()
    }
    // 204 and non-JSON bodies yield null.
    const payload = response.status === 204 ? null : await response.json().catch(() => null)
    return { response, payload }
  }

  async function request(path, options = {}) {
    let token = await hooks.getAccessToken()
    let { response, payload } = await send(path, options, token)

    // 401: the token may simply have expired. Refresh once and retry once.
    if (response.status === 401 && token) {
      const refreshed = await hooks.refreshSession()
      if (refreshed) {
        token = await hooks.getAccessToken()
        ;({ response, payload } = await send(path, options, token))
      }
    }

    if (!response.ok) {
      const error = ApiError.fromResponseBody(payload, response.status)
      if (response.status === 401) hooks.onUnauthorized(error)
      if (response.status === 403) hooks.onForbidden(error)
      throw error
    }
    return payload
  }

  return {
    configure,
    request,
    get: (path, options) => request(path, { ...options, method: 'GET' }),
    post: (path, body, options) => request(path, { ...options, method: 'POST', body }),
    put: (path, body, options) => request(path, { ...options, method: 'PUT', body }),
    patch: (path, body, options) => request(path, { ...options, method: 'PATCH', body }),
    delete: (path, options) => request(path, { ...options, method: 'DELETE' }),
  }
}

export const api = createApiClient({ baseUrl: `${env.apiBaseUrl}${env.apiVersionPrefix}` })
