// Small helpers to keep list-page state (search, filters, page) tidy.

export const PAGE_SIZE = 20

// A new filter value always returns to page 1.
export function withFilter(state, key, value) {
  return { ...state, [key]: value, page: 1 }
}

// Removes empty strings so they are not sent to the backend.
export function cleanParams(params) {
  return Object.fromEntries(Object.entries(params).filter(([, v]) => v !== '' && v !== undefined && v !== null))
}

// "" | "true" | "false" -> undefined | true | false (select inputs hold strings).
export function boolFilter(value) {
  return value === 'true' ? true : value === 'false' ? false : undefined
}
