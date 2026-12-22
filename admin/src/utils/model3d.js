// Helpers for the 3D-model (GLB) upload workflow (see Model3dUpload.jsx). Pure functions, unit-tested.
//
// A 3D filter is a real GLB model rendered on the phone by the custom AR engine. It is NOT a picture: the picture workflow
// (AutoFilterUpload) and this one stay separate, and an image-only filter is never labelled 3D.

export const MAX_MODEL_BYTES = 8 * 1024 * 1024
// The preview photo is a realistic portrait (a camera or AI picture): the backend crops it to a square and optimises it to WebP, so
// the limit is the size of the original, not of what is stored.
export const MAX_THUMBNAIL_BYTES = 12 * 1024 * 1024
const THUMBNAIL_TYPES = ['image/png', 'image/jpeg', 'image/webp']

export const MODEL_KIND_OPTIONS = [
  { value: 'hair', label: 'Hairstyles' },
  { value: 'beard', label: 'Beards' },
]

export const modelKindLabel = (kind) => MODEL_KIND_OPTIONS.find((k) => k.value === kind)?.label ?? 'Unknown'

// Instant feedback before sending; the backend repeats every check (structure, textures, budgets) and stays the authority.
export function validateModelFile(file, kind) {
  if (!file) return 'Choose a .glb file first.'
  if (!/\.glb$/i.test(file.name ?? '')) return 'Use a binary glTF file (.glb).'
  if (file.size === 0) return 'The file is empty.'
  if (file.size > MAX_MODEL_BYTES) return 'The 3D model must be 8 MB or smaller.'
  if (!MODEL_KIND_OPTIONS.some((k) => k.value === kind)) return 'Choose Hairstyles or Beards.'
  return null
}

// A GLB starts with the ASCII bytes "glTF". Checked locally so an obviously wrong file never travels.
export async function hasGlbMagic(file) {
  try {
    const head = new Uint8Array(await file.slice(0, 4).arrayBuffer())
    return head.length === 4 && String.fromCharCode(...head) === 'glTF'
  } catch {
    return false
  }
}

export function validateThumbnail(file) {
  if (!file) return null // optional: one is drawn automatically
  if (!THUMBNAIL_TYPES.includes(file.type)) return 'Use a PNG, JPEG or WebP preview photo.'
  if (file.size === 0) return 'The preview photo is empty.'
  if (file.size > MAX_THUMBNAIL_BYTES) return 'The preview photo must be 12 MB or smaller.'
  return null
}

export const isModelFilter = (filter) => filter?.provider === 'custom_3d'

// The "type" badge of a filters-table row: what the filter really is.
export function typeBadge(filter) {
  switch (filter?.provider) {
    case 'custom_3d':
      return { tone: 'info', label: '3D model', title: 'A GLB model rendered on the phone by the custom AR engine.' }
    case 'model_3d':
      return { tone: 'neutral', label: '3D Lens', title: 'A 3D look published as a Snap Lens.' }
    case 'snap_lens':
      return { tone: 'neutral', label: 'Snap Lens', title: 'A Lens made with Snap tools.' }
    default:
      return { tone: 'neutral', label: '2D image', title: 'A flat picture drawn over the face. Not a 3D model.' }
  }
}

const fmt = (n) => (typeof n === 'number' && Number.isFinite(n) ? n.toLocaleString('en-US') : '-')
export function formatBytes(bytes) {
  if (typeof bytes !== 'number' || !Number.isFinite(bytes)) return '-'
  if (bytes < 1024) return `${bytes} B`
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(0)} KB`
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
}
const cm = (m) => (typeof m === 'number' ? `${(m * 100).toFixed(1)} cm` : '-')

// What the admin is shown after the automatic analysis. Reads the backend metadata defensively.
export function modelSummary(filter) {
  const meta = filter?.model_meta
  if (!meta || typeof meta !== 'object') return { status: 'none', problems: [], warnings: [], rows: [], fit: [] }
  const s = meta.stats ?? {}
  const ext = Array.isArray(s.extentsM) ? s.extentsM : []
  const fit = meta.fit ?? {}
  return {
    status: ['ok', 'needs_review', 'invalid'].includes(meta.status) ? meta.status : 'none',
    problems: Array.isArray(meta.problems) ? meta.problems.map(String) : [],
    warnings: Array.isArray(meta.warnings) ? meta.warnings.map(String) : [],
    rows: [
      ['File size', formatBytes(filter.model_bytes ?? s.bytes)],
      ['Triangles', fmt(s.triangles)],
      ['Vertices', fmt(s.vertices)],
      ['Materials / textures', `${fmt(s.materials)} / ${fmt(s.textures)}`],
      ['Largest texture', s.textureMaxPx ? `${s.textureMaxPx} px` : '-'],
      ['Size (W x H x D)', ext.length === 3 ? ext.map(cm).join(' x ') : '-'],
      ['Shape detected as', s.detectedKind ? modelKindLabel(s.detectedKind) : 'unclear'],
      ['Jaw morph (beard follows the mouth)', Array.isArray(s.morphTargets) && s.morphTargets.includes('jawOpen') ? 'yes' : 'no'],
      ['Sinks into the reference head', typeof s.penetrationRatio === 'number' ? `${(s.penetrationRatio * 100).toFixed(1)}%` : '-'],
      ['Touches the reference head', typeof s.contactRatio === 'number' ? `${(s.contactRatio * 100).toFixed(0)}%` : '-'],
    ],
    // Read-only: computed from the geometry against the fitting template. There is nothing to edit.
    fit: [
      ['Fitting template', fit.template ?? '-'],
      ['Scale', typeof fit.modelScale === 'number' ? fit.modelScale.toFixed(3) : '-'],
      ['Chin anchored', fit.adaptChin ? 'yes' : 'no'],
    ],
  }
}

// Publish only when the automatic analysis says the model is fine, the name is set and the type is the one chosen.
export function canPublishModel({ name, status }) {
  return Boolean(name && name.trim()) && status === 'ok'
}

export function publishBlockedReason({ name, status }) {
  if (!name || !name.trim()) return 'Enter a name.'
  if (status === 'invalid') return 'The model is not usable. Fix the problems below and upload it again.'
  if (status === 'needs_review') return 'The model does not match the fitting template well enough to publish. Upload a corrected model.'
  if (status !== 'ok') return 'The model has not been analysed.'
  return null
}
