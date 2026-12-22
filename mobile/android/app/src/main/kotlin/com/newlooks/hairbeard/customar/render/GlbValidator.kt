package com.newlooks.hairbeard.customar.render

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * A cheap structural check of a binary glTF (GLB) before the bytes go to Filament's native loader: magic, version, the
 * declared length and the first chunk. It deliberately does not parse the JSON (Filament/cgltf does that and returns null on
 * failure); its job is to turn the common bad inputs (empty file, wrong format, truncated download, a PNG instead of a GLB)
 * into a clear error code without crossing into native code with them.
 */
internal object GlbValidator {
    enum class Problem(val code: String) {
        TOO_SMALL("model_invalid"),
        BAD_MAGIC("model_invalid"),
        BAD_VERSION("model_invalid"),
        LENGTH_MISMATCH("model_invalid"),
        NO_JSON_CHUNK("model_invalid"),
        TOO_LARGE("model_too_large"),
    }

    data class Result(val problem: Problem?, val declaredLength: Int = 0) {
        val ok: Boolean get() = problem == null
    }

    const val MAX_BYTES = 64 * 1024 * 1024
    private const val MAGIC = 0x46546C67 // "glTF" little-endian
    private const val CHUNK_JSON = 0x4E4F534A // "JSON"

    fun validate(bytes: ByteArray): Result {
        if (bytes.size > MAX_BYTES) return Result(Problem.TOO_LARGE)
        if (bytes.size < 12 + 8) return Result(Problem.TOO_SMALL)
        val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        if (b.getInt(0) != MAGIC) return Result(Problem.BAD_MAGIC)
        if (b.getInt(4) != 2) return Result(Problem.BAD_VERSION)
        val length = b.getInt(8)
        // The file may carry trailing padding, never fewer bytes than declared.
        if (length < 20 || length > bytes.size) return Result(Problem.LENGTH_MISMATCH)
        val chunkLength = b.getInt(12)
        if (b.getInt(16) != CHUNK_JSON) return Result(Problem.NO_JSON_CHUNK)
        if (chunkLength < 2 || 20L + chunkLength > length) return Result(Problem.LENGTH_MISMATCH)
        return Result(null, length)
    }
}
