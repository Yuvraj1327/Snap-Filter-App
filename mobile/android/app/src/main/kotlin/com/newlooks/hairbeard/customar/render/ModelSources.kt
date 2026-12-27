package com.newlooks.hairbeard.customar.render

import java.io.File

/**
 * Where a model may be loaded from. The Flutter side names a model by asset key or by file path; both are checked here so
 * a bad or hostile argument cannot read arbitrary files or escape the app's own storage.
 */
internal object ModelSources {
    /** Flutter asset keys for 3D models live under `assets/models/` (see pubspec.yaml). */
    private const val ASSET_PREFIX = "assets/models/"

    fun isSafeAssetKey(key: String?): Boolean {
        if (key.isNullOrEmpty() || !key.startsWith(ASSET_PREFIX)) return false
        if (key.contains("..") || key.contains('\\') || key.contains('\u0000')) return false
        val lower = key.lowercase()
        return lower.endsWith(".glb") || lower.endsWith(".gltf")
    }

    /** True when [path] resolves (symlinks included) to a model file inside one of [allowedDirs]. */
    fun isFileAllowed(path: String?, allowedDirs: List<File>): Boolean = isInside(path, allowedDirs, setOf(".glb"))

    /** True when [path] resolves (symlinks included) to a photo (JPEG, PNG or WebP) inside one of [allowedDirs]. */
    fun isImageAllowed(path: String?, allowedDirs: List<File>): Boolean =
        isInside(path, allowedDirs, setOf(".jpg", ".jpeg", ".png", ".webp"))

    private fun isInside(path: String?, allowedDirs: List<File>, extensions: Set<String>): Boolean {
        if (path.isNullOrEmpty()) return false
        val lower = path.lowercase()
        if (extensions.none { lower.endsWith(it) }) return false
        return try {
            val canonical = File(path).canonicalFile
            allowedDirs.any { dir ->
                val base = dir.canonicalFile
                canonical.path.startsWith(base.path + File.separator)
            }
        } catch (_: Exception) {
            false
        }
    }
}
