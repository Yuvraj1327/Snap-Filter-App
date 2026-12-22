// The three stored files of a filter. Used by the asset manager and its tests.

export const SLOTS = [
  { kind: 'thumbnail', label: 'Thumbnail', pathKey: 'thumbnail_path', required: true, image: true, hint: 'Shown in the filter list (PNG, JPEG or WebP, up to 2 MB).' },
  { kind: 'asset', label: 'AR asset', pathKey: 'asset_path', required: true, image: false, hint: 'Stored exactly as uploaded; no AR format has been chosen yet.' },
  { kind: 'preview', label: 'Preview', pathKey: 'preview_path', required: false, image: true, hint: 'Optional larger image (PNG, JPEG or WebP, up to 2 MB).' },
]

// 3D filters: one realistic portrait stands for the thumbnail and the preview (uploaded through the dedicated endpoint).
export const PHOTO_SLOT = {
  kind: 'photo',
  label: 'Preview photo',
  pathKey: 'thumbnail_path',
  required: true,
  image: true,
  hint: 'A realistic portrait of a person wearing this look (PNG, JPEG or WebP up to 12 MB). Cropped to a square and optimised to WebP automatically. Shown in the camera, Explore and Home as a thumbnail; the live effect is always the 3D model.',
}

export const fileName = (path) => (path ? path.split('/').pop() : null)

// Which required files a filter still lacks (drives the "needs files" badges).
export function missingFiles(filter) {
  return SLOTS.filter((s) => !filter[s.pathKey]).map((s) => s.label)
}
