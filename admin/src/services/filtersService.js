import { api } from './apiClient.js'
import { putToSignedUrl } from './storageUpload.js'

// kind -> the AdminFilterOut path field it fills in.
export const UPLOAD_KINDS = Object.freeze({
  asset: 'asset_path',
  thumbnail: 'thumbnail_path',
  preview: 'preview_path',
})

export const filtersService = {
  list: (params, options) => api.get('/admin/filters', { ...options, query: params }),
  get: (id, options) => api.get(`/admin/filters/${id}`, options),
  create: (body) => api.post('/admin/filters', body),
  update: (id, body) => api.patch(`/admin/filters/${id}`, body),
  enable: (id) => api.post(`/admin/filters/${id}/enable`),
  disable: (id) => api.post(`/admin/filters/${id}/disable`),
  // Also deletes the stored files (done by the backend).
  remove: (id) => api.delete(`/admin/filters/${id}`),

  // 1) ask FastAPI for a signed URL  2) PUT the file there  3) point the filter at it.
  // The file is uploaded as-is: the admin panel neither validates nor interprets AR
  // asset content, because no AR SDK (and so no asset format) has been selected.
  // The backend removes the replaced object once the new path is saved.
  async uploadFile(filter, kind, file, { fetchImpl } = {}) {
    if (!(kind in UPLOAD_KINDS)) throw new Error(`Unknown upload kind: ${kind}`)
    const signed = await api.post(`/admin/filters/${filter.id}/uploads`, { kind, filename: file.name })
    await putToSignedUrl(signed.upload_url, file, { fetchImpl })
    return api.patch(`/admin/filters/${filter.id}`, { [UPLOAD_KINDS[kind]]: signed.path })
  },
  // Upload-only workflow: the picture is sent as it is and the backend detects hair/beard, crops and
  // optimises it, makes the thumbnail and preview and calculates the alignment. The filter is created
  // INACTIVE; `publish` makes it live. Nothing technical is entered here.
  autoUpload: (file, { name, kind, signal } = {}) =>
    api.post('/admin/filters/auto', file, { query: { filename: file.name, name, kind }, signal }),
  // 3D workflow: a .glb is sent as it is; the backend validates it, measures it against the fitting template, derives the fit,
  // draws a thumbnail and a preview and creates a custom 3D filter INACTIVE. `kind` is the admin's choice (Hairstyles / Beards),
  // checked against the model's shape. No offsets, rotations or scale are entered anywhere.
  autoUpload3d: (file, { name, kind, signal } = {}) =>
    api.post('/admin/filters/auto-3d', new Blob([file], { type: 'model/gltf-binary' }), {
      query: { filename: file.name, name: name || undefined, kind },
      signal,
    }),
  // The realistic human portrait of a filter (any type): sent as it is; the backend crops it to a square, optimises it to WebP and
  // replaces only the thumbnail and preview. The 3D model, its alignment and whether the filter is published are not touched.
  setPreviewImage: (filter, file, { signal } = {}) =>
    api.put(`/admin/filters/${filter.id}/preview-image`, new Blob([file], { type: file.type || 'image/png' }), { signal }),
  // Correct the detected type (the backend redraws the preview and moves the filter to the right category).
  setKind: (id, kind) => api.patch(`/admin/filters/${id}`, { kind }),
  // Publish = save the (possibly edited) name and the checked type, then enable. For a filter whose detected type
  // was uncertain the type is ALWAYS sent, even when unchanged: that is the admin's confirmation, and the backend
  // refuses to publish an unconfirmed one.
  async publish(filter, { name, kind }) {
    const changes = {}
    const unconfirmed = filter.asset_meta?.needs_review === true
    if (kind && (kind !== filter.kind || unconfirmed)) changes.kind = kind
    if (name && name !== filter.name) changes.name = name
    if (Object.keys(changes).length) await api.patch(`/admin/filters/${filter.id}`, changes)
    return api.post(`/admin/filters/${filter.id}/enable`)
  },
  // Clears a slot (e.g. removes the preview). The backend decides what happens to the stored object.
  clearFile: (filter, kind) => api.patch(`/admin/filters/${filter.id}`, { [UPLOAD_KINDS[kind]]: null }),
}

// Create or update a filter, then upload any chosen files. A failed upload never
// loses the saved filter: it is returned with the failures so the UI can retry them.
//   files: { thumbnail?: File, asset?: File, preview?: File }
export async function saveFilterWithFiles({ id, body, files = {} }, { fetchImpl } = {}) {
  let filter = id ? await filtersService.update(id, body) : await filtersService.create(body)
  const failures = []
  for (const kind of Object.keys(UPLOAD_KINDS)) {
    const file = files[kind]
    if (!file) continue
    try {
      filter = await filtersService.uploadFile(filter, kind, file, { fetchImpl })
    } catch (error) {
      failures.push({ kind, error })
    }
  }
  return { filter, failures }
}
