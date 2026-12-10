// Single error type thrown by the service layer. It mirrors the backend error
// envelope documented in docs/ARCHITECTURE.md:
//   { "error": { "code": "not_found", "message": "...", "details": null } }

export class ApiError extends Error {
  constructor({ code, message, status = null, details = null }) {
    super(message)
    this.name = 'ApiError'
    this.code = code
    this.status = status
    this.details = details
  }

  static network() {
    return new ApiError({
      code: 'network_error',
      message: 'Unable to reach the server. Check your connection.',
    })
  }

  static unknown(status = null) {
    return new ApiError({
      code: 'unknown_error',
      message: 'Something went wrong. Please try again.',
      status,
    })
  }

  // Parses the backend envelope; falls back to an unknown error.
  static fromResponseBody(body, status = null) {
    const error = body?.error
    if (typeof error?.code === 'string' && typeof error?.message === 'string') {
      return new ApiError({
        code: error.code,
        message: error.message,
        status,
        details: error.details ?? null,
      })
    }
    return ApiError.unknown(status)
  }

  get isUnauthorized() {
    return this.status === 401
  }

  get isForbidden() {
    return this.status === 403
  }
}

// Duck-typed so it also works across duplicate module copies (HMR, test loaders).
export function isApiError(error) {
  return error instanceof ApiError || (error?.name === 'ApiError' && typeof error.code === 'string')
}

// Turns any thrown value into a message that is safe to show an admin.
export function errorMessage(error) {
  if (isApiError(error)) return error.message
  return ApiError.unknown().message
}

// Validation failures (HTTP 422) carry per-field details; this flattens them
// to `{ fieldName: message }` so forms can show them next to the inputs.
export function fieldErrors(error) {
  const details = isApiError(error) ? error.details : null
  const list = Array.isArray(details) ? details : (details?.errors ?? [])
  const result = {}
  for (const item of list) {
    const loc = Array.isArray(item?.loc) ? item.loc : []
    const name = loc[loc.length - 1]
    if (typeof name === 'string' && typeof item?.msg === 'string' && !(name in result)) {
      result[name] = item.msg
    }
  }
  return result
}
