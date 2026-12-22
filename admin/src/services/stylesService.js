import { api } from './apiClient.js'
import { filtersService } from './filtersService.js'

// Hairstyles (`/admin/hairstyles`) and Beards & Moustaches (`/admin/beard-styles`) are two views over the same filter records, so
// creating, editing, publishing and deleting here changes the very records Filter Management shows; nothing is copied.
// Uploading is the existing automatic 3D workflow plus a duplicate guard; the portrait uses the existing preview-image endpoint.
function createStylesService(section) {
  const base = `/admin/${section}`
  return {
    summary: (options) => api.get(`${base}/summary`, options),
    list: (params, options) => api.get(base, { ...options, query: params }),
    // Real filters of the app that have no hair/beard type yet (added by hand), and the action that gives them one.
    listUnclassified: (params, options) => api.get(`${base}/unclassified`, { ...options, query: params }),
    classify: (id, style) => api.post(`${base}/unclassified/${id}/classify`, style ? { style } : undefined),
    get: (id, options) => api.get(`${base}/${id}`, options),
    // The raw .glb is the request body. Creates a DRAFT; 409 `duplicate_style` / `duplicate_model` when it already exists.
    upload: (file, { name, style, signal } = {}) =>
      api.post(`${base}/upload-3d`, new Blob([file], { type: 'model/gltf-binary' }), {
        query: { filename: file.name, name: name || undefined, style: style || undefined },
        signal,
      }),
    update: (id, body) => api.patch(`${base}/${id}`, body),
    publish: (id) => api.post(`${base}/${id}/publish`),
    unpublish: (id) => api.post(`${base}/${id}/unpublish`),
    // The backend refuses unless the exact name is sent back; the UI asks the admin to confirm first.
    remove: (item) => api.delete(`${base}/${item.id}`, { query: { confirm_name: item.name } }),
    // A realistic portrait of a person with this look (any filter): replaces only the thumbnail and preview.
    setPhoto: (item, file, options) => filtersService.setPreviewImage(item, file, options),
  }
}

export const hairstylesService = createStylesService('hairstyles')
export const beardStylesService = createStylesService('beard-styles')

// Looks that ship INSIDE the Flutter app (2D pictures and 3D models in the app bundle). They are not database records, so they
// cannot be edited here; the list is generated from the app's source (backend/scripts/sync_bundled_filters.py).
export const bundledFiltersService = {
  get: (options) => api.get('/admin/bundled-filters', options),
}
