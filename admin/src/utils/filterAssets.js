// The three stored files of a filter. Used by the asset manager and its tests.

export const SLOTS = [
  { kind: 'thumbnail', label: 'Thumbnail', pathKey: 'thumbnail_path', required: true, image: true, hint: 'Shown in the filter list (PNG, JPEG or WebP, up to 2 MB).' },
  { kind: 'asset', label: 'AR asset', pathKey: 'asset_path', required: true, image: false, hint: 'Stored exactly as uploaded; no AR format has been chosen yet.' },
  { kind: 'preview', label: 'Preview', pathKey: 'preview_path', required: false, image: true, hint: 'Optional larger image (PNG, JPEG or WebP, up to 2 MB).' },
]

export const fileName = (path) => (path ? path.split('/').pop() : null)

// Which required files a filter still lacks (drives the "needs files" badges).
export function missingFiles(filter) {
  return SLOTS.filter((s) => !filter[s.pathKey]).map((s) => s.label)
}
