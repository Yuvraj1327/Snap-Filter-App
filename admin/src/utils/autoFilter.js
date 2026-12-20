// Helpers for the upload-only filter workflow (see AutoFilterUpload.jsx). Pure functions, unit-tested.

export const MAX_PICTURE_BYTES = 8 * 1024 * 1024
const ACCEPTED = ['image/png', 'image/webp']

export const KIND_OPTIONS = [
  { value: 'hair', label: 'Hairstyle' },
  { value: 'beard', label: 'Beard' },
]

export const kindLabel = (kind) => KIND_OPTIONS.find((k) => k.value === kind)?.label ?? 'Unknown'

// Instant feedback before sending; the backend repeats every check and stays the authority.
export function validateFilterPicture(file) {
  if (!file) return 'Choose a picture first.'
  if (!ACCEPTED.includes(file.type)) return 'Use a PNG or WebP picture with a transparent background.'
  if (file.size === 0) return 'The file is empty.'
  if (file.size > MAX_PICTURE_BYTES) return 'The picture must be 8 MB or smaller.'
  return null
}

// What the admin should be told about an automatically processed filter.
export function reviewNotes(filter) {
  const meta = filter?.asset_meta ?? {}
  return {
    needsReview: meta.needs_review === true,
    warnings: Array.isArray(meta.warnings) ? meta.warnings : [],
  }
}

// Whether the Publish button may be pressed. A type the system was unsure about must be ticked off by a person.
export function canPublish({ name, needsReview, typeChecked }) {
  return Boolean(name && name.trim()) && (!needsReview || Boolean(typeChecked))
}

// The badge a filters-table row shows for its automatic placement; null for hand-made filters and healthy ones.
export function placementBadge(filter) {
  switch (filter?.placement_status) {
    case 'needs_review':
      return { tone: 'warning', label: 'Check type', title: 'The detected hairstyle/beard type is uncertain. Open it and confirm before publishing.' }
    case 'invalid':
      return { tone: 'danger', label: 'Placement invalid', title: 'The placement data is missing or unusable. It cannot be published; re-upload the picture.' }
    default:
      return null
  }
}
