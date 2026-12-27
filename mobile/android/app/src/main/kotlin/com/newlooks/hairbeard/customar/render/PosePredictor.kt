package com.newlooks.hairbeard.customar.render

import com.newlooks.hairbeard.customar.PoseMath
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Closes the gap between the pose and the picture.
 *
 * The facial pose of a camera frame arrives after MediaPipe has analysed it (tens of milliseconds), while the preview keeps showing
 * newer frames: on a head turn the 3D model trails the face. The audit (docs/CUSTOM_AR_ENGINE_AUDIT.md, "Latency / extrapolation")
 * asked for constant-velocity prediction and none existed. This keeps a smoothed linear and angular velocity of the (already
 * smoothed) pose and extrapolates it by the age of the sample, so the model is drawn where the face is NOW, not where it was.
 *
 * Safety rules, because extrapolation amplifies noise:
 *  * a dead band: below a small speed nothing is predicted, so a still head never shimmers;
 *  * the prediction is capped in distance and angle, so a wrong velocity can never throw the model far away;
 *  * it never predicts across a gap (a pause in samples resets the velocity).
 *
 * Pure maths (no Android or Filament types): unit-tested on the JVM (PosePredictorTest). The constants are starting values: the
 * real preview latency and the best gain must be tuned on physical devices.
 */
internal class PosePredictor(
    private val velocityTauSec: Double = 0.06,
    private val deadBandCmPerSec: Double = 2.5,
    private val deadBandDegPerSec: Double = 8.0,
    private val maxShiftCm: Double = 3.0,
    private val maxTurnDeg: Double = 10.0,
    private val maxGapSec: Double = 0.2,
) {
    private var lastT = Double.NaN
    private var lastQ: DoubleArray? = null
    private val lastPos = DoubleArray(3)
    private val vel = DoubleArray(3) // cm/s
    private val omega = DoubleArray(3) // rad/s, rotation vector in camera space
    private var samples = 0

    /** Samples seen since the last reset; prediction needs at least two. */
    val sampleCount: Int get() = samples

    fun reset() {
        lastT = Double.NaN
        lastQ = null
        vel.fill(0.0)
        omega.fill(0.0)
        samples = 0
    }

    /** Feeds one smoothed pose (column-major, centimetres) taken at [timeSec] (monotonic seconds). */
    fun update(timeSec: Double, matrix: FloatArray) {
        var q = PoseMath.quaternionOf(matrix)
        val prev = lastQ
        if (prev != null && dot(q, prev) < 0) q = DoubleArray(4) { -q[it] } // same rotation, continuous sign
        val pos = doubleArrayOf(matrix[12].toDouble(), matrix[13].toDouble(), matrix[14].toDouble())
        val dt = timeSec - lastT
        if (prev == null || !lastT.isFinite() || dt <= 1e-4 || dt > maxGapSec) {
            vel.fill(0.0)
            omega.fill(0.0)
            samples = 1
        } else {
            val a = 1.0 - exp(-dt / velocityTauSec)
            for (i in 0 until 3) vel[i] += ((pos[i] - lastPos[i]) / dt - vel[i]) * a
            // q = dq * prev  =>  dq = q * conj(prev): the rotation applied in camera space between the two samples.
            val dq = multiply(q, conjugate(prev))
            val w = dq[3].coerceIn(-1.0, 1.0)
            var angle = 2.0 * acos(w)
            if (angle > Math.PI) angle -= 2.0 * Math.PI
            val s = sqrt(max(0.0, 1.0 - w * w))
            if (s > 1e-6) {
                val k = angle / s / dt
                for (i in 0 until 3) omega[i] += (dq[i] * k - omega[i]) * a
            } else {
                for (i in 0 until 3) omega[i] += (0.0 - omega[i]) * a
            }
            samples++
        }
        lastT = timeSec
        lastQ = q
        for (i in 0 until 3) lastPos[i] = pos[i]
    }

    /**
     * The pose [horizonSec] after the last sample, extrapolated at constant velocity; [matrix] is that last sample (returned as is
     * when there is nothing to predict). A new array is returned only when the pose actually moved.
     */
    fun predict(horizonSec: Double, matrix: FloatArray): FloatArray {
        val q0 = lastQ
        if (q0 == null || samples < 2 || !(horizonSec > 0.0)) return matrix
        val speed = sqrt(vel[0] * vel[0] + vel[1] * vel[1] + vel[2] * vel[2])
        val spin = sqrt(omega[0] * omega[0] + omega[1] * omega[1] + omega[2] * omega[2])
        val moveGain = deadBand(speed, deadBandCmPerSec)
        val turnGain = deadBand(Math.toDegrees(spin), deadBandDegPerSec)
        if (moveGain == 0.0 && turnGain == 0.0) return matrix
        val out = matrix.copyOf()
        if (moveGain > 0.0) {
            var shift = speed * horizonSec * moveGain
            val k = if (shift > maxShiftCm) maxShiftCm / shift else 1.0
            shift = min(shift, maxShiftCm)
            for (i in 0 until 3) out[12 + i] = (matrix[12 + i] + vel[i] * horizonSec * moveGain * k).toFloat()
        }
        if (turnGain > 0.0) {
            var angle = spin * horizonSec * turnGain
            val cap = Math.toRadians(maxTurnDeg)
            if (angle > cap) angle = cap
            val axis = DoubleArray(3) { omega[it] / spin }
            val half = angle / 2.0
            val dq = doubleArrayOf(axis[0] * sin(half), axis[1] * sin(half), axis[2] * sin(half), cos(half))
            val q = PoseMath.normalize(multiply(dq, q0))
            val scale = sqrt(matrix[0] * matrix[0] + matrix[1] * matrix[1] + matrix[2] * matrix[2]).toDouble()
            val rotated = PoseMath.matrixFrom(q, scale, out[12].toDouble(), out[13].toDouble(), out[14].toDouble())
            return rotated
        }
        return out
    }

    /** 0 below [threshold], rising smoothly to 1 at twice the threshold (no jump when a slow drift crosses the limit). */
    private fun deadBand(value: Double, threshold: Double): Double {
        if (value <= threshold) return 0.0
        val t = ((value - threshold) / threshold).coerceIn(0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private fun dot(a: DoubleArray, b: DoubleArray) = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]

    private fun conjugate(q: DoubleArray) = doubleArrayOf(-q[0], -q[1], -q[2], q[3])

    /** Hamilton product a * b, quaternions as (x, y, z, w). */
    private fun multiply(a: DoubleArray, b: DoubleArray): DoubleArray = doubleArrayOf(
        a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
        a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
        a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
        a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
    )

    companion object {
        /** Magnitude helper for tests. */
        fun speedOf(a: FloatArray, b: FloatArray, dtSec: Double): Double =
            sqrt(((a[12] - b[12]).let { it * it } + (a[13] - b[13]).let { it * it } + (a[14] - b[14]).let { it * it }).toDouble()) / abs(dtSec)
    }
}
