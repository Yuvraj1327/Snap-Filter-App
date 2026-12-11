import { api } from './apiClient.js'
import { putToSignedUrl } from './storageUpload.js'

// The signed-in admin's own profile and preferences (FastAPI). Email and password live in
// Supabase Auth: see securityService.js.
export const accountService = {
  getProfile: (options) => api.get('/admin/me/profile', options),
  updateProfile: (body) => api.patch('/admin/me/profile', body),
  async uploadAvatar(file, { fetchImpl } = {}) {
    const signed = await api.post('/admin/me/avatar-upload', { filename: file.name })
    await putToSignedUrl(signed.upload_url, file, { fetchImpl })
    return api.patch('/admin/me/profile', { avatar_path: signed.path })
  },
  removeAvatar: () => api.patch('/admin/me/profile', { avatar_path: null }),
  getPreferences: (options) => api.get('/admin/me/preferences', options),
  savePreferences: (body) => api.put('/admin/me/preferences', body),
}
