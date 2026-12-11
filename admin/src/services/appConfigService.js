import { api } from './apiClient.js'
import { putToSignedUrl } from './storageUpload.js'

export const appConfigService = {
  getSettings: (options) => api.get('/admin/app-settings', options),
  updateSettings: (body) => api.patch('/admin/app-settings', body),
  // 1) signed URL  2) PUT the file  3) point the settings at it. The backend removes the old logo.
  async uploadLogo(file, { fetchImpl } = {}) {
    const signed = await api.post('/admin/app-settings/logo-upload', { filename: file.name })
    await putToSignedUrl(signed.upload_url, file, { fetchImpl })
    return api.patch('/admin/app-settings', { logo_path: signed.path })
  },
  removeLogo: () => api.patch('/admin/app-settings', { logo_path: null }),

  listLanguages: (options) => api.get('/admin/languages', options),
  createLanguage: (body) => api.post('/admin/languages', body),
  updateLanguage: (code, body) => api.patch(`/admin/languages/${encodeURIComponent(code)}`, body),
  makeDefaultLanguage: (code) => api.post(`/admin/languages/${encodeURIComponent(code)}/default`),
  removeLanguage: (code) => api.delete(`/admin/languages/${encodeURIComponent(code)}`),
}
