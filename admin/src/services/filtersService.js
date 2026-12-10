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
