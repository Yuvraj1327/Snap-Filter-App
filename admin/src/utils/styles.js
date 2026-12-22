// Pure helpers behind the Hairstyles and Beards & Moustaches sections (see components/styles). Nothing here invents data: every
// figure is a count the backend returned from the database.

import { formatNumber } from './format.js'
import { MAX_MODEL_BYTES, modelSummary, publishBlockedReason, validateThumbnail } from './model3d.js'
import { validateCategory } from './validation.js'

export const SECTIONS = {
  hair: {
    kind: 'hair',
    title: 'Hairstyles',
    singular: 'hairstyle',
    description: 'Every hairstyle in the app: upload a 3D model, add a realistic preview photo, check it and publish it.',
    emptyTitle: 'No hairstyles yet',
    emptyText: 'Upload the first hairstyle (.glb) to get started.',
    uploadLabel: 'Upload hairstyle',
  },
  beard: {
    kind: 'beard',
    title: 'Beards & Moustaches',
    singular: 'beard or moustache',
    description: 'Every beard and moustache in the app: upload a 3D model, add a realistic preview photo, check it and publish it.',
    emptyTitle: 'No beards or moustaches yet',
    emptyText: 'Upload the first beard or moustache (.glb) to get started.',
    uploadLabel: 'Upload beard / moustache',
  },
}

export const BEARD_STYLE_OPTIONS = [
  { value: 'beard', label: 'Beard' },
  { value: 'moustache', label: 'Moustache' },
]
export const beardStyleLabel = (style) => BEARD_STYLE_OPTIONS.find((o) => o.value === style)?.label ?? '—'

export const STATUS_OPTIONS = [
  { value: 'published', label: 'Published' },
  { value: 'draft', label: 'Draft' },
]

export const TYPE_OPTIONS = [
  { value: 'custom_3d', label: '3D model' },
  { value: 'overlay_2d', label: '2D picture' },
  { value: 'snap_lens', label: 'Snap Lens' },
  { value: 'model_3d', label: '3D Lens' },
]

// Published = active in the database. It is only visible to customers while its category is active too (`live`).
export function statusBadge(item) {
  if (!item?.is_active) return { tone: 'neutral', label: 'Draft', title: 'Inactive: customers cannot see it.' }
  if (!item.live) return { tone: 'warning', label: 'Published, hidden', title: 'Published, but its category is disabled, so customers cannot see it.' }
  return { tone: 'success', label: 'Published', title: 'Active and visible to customers.' }
}

// What the Total / Published / Draft cards say, straight from the summary counts.
export function summaryCards(summary, section) {
  if (!summary) return []
  const noun = section.kind === 'hair' ? 'hairstyles' : 'styles'
  const share = (n) => (summary.total ? `${Math.round((n / summary.total) * 100)}% of ${noun}` : `No ${noun} yet`)
  const cards = [
    { key: 'total', icon: 'layers', tone: 'indigo', label: `Total ${noun} (catalogue)`, value: formatNumber(summary.total), hint: `${formatNumber(summary.types.models_3d)} 3D · ${formatNumber(summary.types.images_2d)} 2D${summary.types.lenses ? ` · ${formatNumber(summary.types.lenses)} Lens` : ''}` },
    { key: 'published', icon: 'play', tone: 'green', label: 'Published (active)', value: formatNumber(summary.published), hint: summary.published_hidden ? `${formatNumber(summary.published_hidden)} hidden by a disabled category` : share(summary.published) },
    { key: 'draft', icon: 'pause', tone: 'pink', label: 'Draft (inactive)', value: formatNumber(summary.draft), hint: share(summary.draft) },
  ]
  for (const s of summary.by_style ?? []) {
    cards.push({
      key: s.style,
      icon: s.style === 'moustache' ? 'mustache' : 'user',
      tone: s.style === 'moustache' ? 'amber' : 'blue',
      label: s.style === 'moustache' ? 'Moustaches' : 'Beards',
      value: formatNumber(s.total),
      hint: `${formatNumber(s.published)} published · ${formatNumber(s.draft)} draft`,
    })
  }
  return cards
}

// Things the summary says need a person, as plain sentences (empty when everything is fine).
export function attentionNotes(summary) {
  if (!summary) return []
  const n = (count, one, many) => `${count} ${count === 1 ? one : many}`
  const notes = []
  if (summary.needs_attention > 0) notes.push(`${n(summary.needs_attention, '3D model did', '3D models did')} not pass the automatic check and cannot be published.`)
  if (summary.without_human_photo > 0) notes.push(`${n(summary.without_human_photo, '3D model still shows', '3D models still show')} the automatic drawing instead of a realistic photo.`)
  if (summary.published_hidden > 0) notes.push(`${n(summary.published_hidden, 'published item is', 'published items are')} hidden because ${summary.published_hidden === 1 ? 'its' : 'their'} category is disabled.`)
  return notes
}

// Instant feedback before sending; the backend repeats every check and stays the authority.
export function validateStyleUpload({ file, photo, kind, style }) {
  if (!file) return { file: 'Choose a .glb file first.' }
  const problems = {}
  if (!/\.glb$/i.test(file.name ?? '')) problems.file = 'Use a binary glTF file (.glb).'
  else if (file.size === 0) problems.file = 'The file is empty.'
  else if (file.size > MAX_MODEL_BYTES) problems.file = 'The 3D model must be 8 MB or smaller.'
  if (kind === 'beard' && !BEARD_STYLE_OPTIONS.some((o) => o.value === style)) problems.style = 'Choose Beard or Moustache.'
  const photoProblem = validateThumbnail(photo)
  if (photoProblem) problems.photo = photoProblem
  return problems
}

// Can the item be published now, and what should the admin still know first?
export function publishCheck(item) {
  if (!item) return { ok: false, reason: 'Nothing selected.', warnings: [] }
  const warnings = []
  if (!item.has_human_photo) warnings.push('No realistic preview photo yet: customers will see the automatic drawing.')
  if (item.provider === 'custom_3d') {
    const status = modelSummary(item).status
    const reason = publishBlockedReason({ name: item.name, status })
    return { ok: !reason, reason, warnings }
  }
  if (!item.asset_path || !item.thumbnail_path) return { ok: false, reason: 'It needs its picture and thumbnail before it can be published.', warnings }
  if (item.placement_status === 'invalid') return { ok: false, reason: 'Its placement data is missing or invalid.', warnings }
  if (item.placement_status === 'needs_review') return { ok: false, reason: 'Its detected type is not confirmed yet (Filter Management).', warnings }
  return { ok: true, reason: null, warnings }
}

// Deleting asks the admin to type the item's name; the backend asks for the same name again.
export const deleteConfirmed = (item, typed) => Boolean(item?.name) && String(typed ?? '').trim() === item.name.trim()

// Name, description and sort order follow the same limits as a category / filter (mirrors the backend schema).
export const validateStyleEdit = (values) => validateCategory(values)

// Everything a customer can use in the Flutter app: the looks built into the app plus the database catalogue, as counted by the
// backend. Built-in looks are never double counted (a look shipped as both a 2D picture and a 3D model is one look).
export function appFilterCards(app, bundled) {
  if (!app) return []
  const b = bundled ?? { total: 0, hair: 0, beard: 0, moustache: 0 }
  const types = [`${formatNumber(app.models_3d)} 3D`, `${formatNumber(app.images_2d)} 2D`, ...(app.lenses ? [`${formatNumber(app.lenses)} Lens`] : [])].join(' · ')
  const split = (builtIn, catalogue) => `${formatNumber(builtIn)} built into the app · ${formatNumber(catalogue)} in the catalogue`
  return [
    { key: 'all', icon: 'layers', tone: 'indigo', label: 'All filters in the app', value: formatNumber(b.total + app.total), hint: split(b.total, app.total) },
    { key: 'hair', icon: 'scissors', tone: 'green', label: 'Hairstyle filters', value: formatNumber(b.hair + app.hair), hint: split(b.hair, app.hair) },
    { key: 'beard', icon: 'mustache', tone: 'amber', label: 'Beard & moustache filters', value: formatNumber(b.beard + app.beard), hint: `${split(b.beard, app.beard)}${b.moustache ? ` (${formatNumber(b.moustache)} moustache built in)` : ''}` },
    { key: 'untyped', icon: 'sliders', tone: app.unclassified ? 'pink' : 'blue', label: 'Catalogue, no type yet', value: formatNumber(app.unclassified), hint: app.unclassified ? `Sort them below · catalogue: ${types}` : `Every catalogue filter has a type · ${types}` },
  ]
}
