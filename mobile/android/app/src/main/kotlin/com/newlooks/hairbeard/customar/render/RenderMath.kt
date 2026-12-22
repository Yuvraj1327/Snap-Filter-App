package com.newlooks.hairbeard.customar.render

import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Pure 4x4 helpers for the renderer (no Android or Filament types, so they are unit-testable on the JVM).
 *
 * Conventions (shared with Dart `ArTransform3D` and the iOS twin): column-major, 16 numbers, `m[col * 4 + row]`, the
 * translation in `m[12..14]`, right-handed, +Y up, the camera looks down -Z, units are METRES.
 */
internal object RenderMath {
    fun identity(): FloatArray = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)

    fun translation(x: Float, y: Float, z: Float): FloatArray = identity().also {
        it[12] = x
        it[13] = y
        it[14] = z
    }

    /** `a * b` (apply b first, then a). */
    fun multiply(a: FloatArray, b: FloatArray): FloatArray {
        val out = FloatArray(16)
        for (col in 0 until 4) {
            for (row in 0 until 4) {
                var sum = 0f
                for (k in 0 until 4) sum += a[k * 4 + row] * b[col * 4 + k]
                out[col * 4 + row] = sum
            }
        }
        return out
    }

    /** Every entry is finite. */
    fun isFinite(m: FloatArray?): Boolean = m != null && m.size == 16 && m.all { it.isFinite() }

    /**
     * Accepts a matrix that is a rigid motion with uniform-ish scale: last row `[0 0 0 1]`, each of the three basis
     * columns of a usable length. Anything else (NaN, perspective rows, collapsed or exploding scale) is rejected so a bad
     * tracker frame can never reach the GPU as a degenerate model matrix.
     */
    fun validated(m: FloatArray?): FloatArray? {
        if (!isFinite(m)) return null
        m!!
        val eps = 1e-3f
        if (abs(m[3]) > eps || abs(m[7]) > eps || abs(m[11]) > eps || abs(m[15] - 1f) > eps) return null
        for (c in 0 until 3) {
            val len = sqrt(m[c * 4] * m[c * 4] + m[c * 4 + 1] * m[c * 4 + 1] + m[c * 4 + 2] * m[c * 4 + 2])
            if (len < MIN_SCALE || len > MAX_SCALE) return null
        }
        return m.copyOf()
    }

    /**
     * MediaPipe's face pose matrix maps the canonical face (CENTIMETRES) into camera space (centimetres). The renderer works in
     * metres and the GLB models are in metres, so rotation and scale are kept and only the translation is divided by 100.
     * (Derivation: S(0.01) * P * S(100) = [A | t * 0.01].) Returns null for an invalid matrix.
     */
    fun facePoseCmToMetres(m: FloatArray?): FloatArray? {
        val ok = validated(m) ?: return null
        ok[12] *= CM_TO_M
        ok[13] *= CM_TO_M
        ok[14] *= CM_TO_M
        return ok
    }

    const val CM_TO_M = 0.01f
    const val MIN_SCALE = 1e-4f
    const val MAX_SCALE = 1e3f
}

/** Accepts the number containers a Flutter StandardMessageCodec can deliver for a Float64List / Float32List / List<double>. */
internal fun toFloatArray(value: Any?): FloatArray? = when (value) {
    is FloatArray -> value.copyOf()
    is DoubleArray -> FloatArray(value.size) { value[it].toFloat() }
    is List<*> -> if (value.all { it is Number }) FloatArray(value.size) { (value[it] as Number).toFloat() } else null
    else -> null
}
