package com.newlooks.hairbeard.customar

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Pure maths for the face-tracking output (no Android or MediaPipe types, so it is unit-tested on the JVM).
 *
 * Conventions (MediaPipe face geometry, verified in its source): the facial transformation matrix maps the canonical
 * face (centimetres, +X to the face's right, +Y up, +Z out of the face) into a right-handed camera space (OpenGL style:
 * +X right, +Y up, the camera looks down -Z). It contains uniform scale, rotation and translation only; the last row is
 * [0 0 0 1]. It assumes a 63 degree vertical field of view.
 *
 * We always hand out matrices COLUMN-MAJOR (element (row r, column c) at index c * 4 + r), the OpenGL/Filament layout.
 */
object PoseMath {
    private const val EPS = 1e-3f

    /** A head pose. Angles are degrees in camera space of the *un-mirrored* camera image. */
    data class Pose(
        /** Rotation about Y. Positive = the nose turns towards camera +X (image right). */
        val yaw: Double,
        /** Positive = the face looks up. */
        val pitch: Double,
        /** Rotation about the viewing axis. Positive = the head tilts counter-clockwise in the un-mirrored image. */
        val roll: Double,
        /** Uniform scale of the canonical face (1.0 = the canonical 15.3 cm wide face). */
        val scale: Double,
        /** Translation in centimetres, camera space. */
        val tx: Double,
        val ty: Double,
        val tz: Double,
    )

    /**
     * Returns the 4x4 matrix in column-major order, or null if [m] is not a valid similarity transform.
     * MediaPipe packs the matrix column-major; a row-major layout is detected by its last row and transposed, so the rest of
     * the app can rely on one layout. A matrix with zero translation is ambiguous and is taken as column-major.
     */
    fun normalizeMatrix(m: FloatArray?): FloatArray? {
        if (m == null || m.size != 16 || m.any { !it.isFinite() }) return null
        if (abs(m[15] - 1f) > EPS) return null
        val colMajor = abs(m[3]) < EPS && abs(m[7]) < EPS && abs(m[11]) < EPS
        val rowMajor = abs(m[12]) < EPS && abs(m[13]) < EPS && abs(m[14]) < EPS
        val out = when {
            colMajor -> m.copyOf()
            rowMajor -> FloatArray(16) { i -> m[(i % 4) * 4 + i / 4] } // transpose
            else -> return null
        }
        val s = columnLength(out, 0)
        return if (s.isFinite() && s > 1e-6f) out else null
    }

    private fun columnLength(m: FloatArray, c: Int): Float {
        val a = m[c * 4]
        val b = m[c * 4 + 1]
        val d = m[c * 4 + 2]
        return sqrt(a * a + b * b + d * d)
    }

    /** Extracts yaw, pitch, roll, scale and translation from a column-major matrix from [normalizeMatrix]. */
    fun poseOf(m: FloatArray): Pose {
        val s = columnLength(m, 0).toDouble()
        // Rotation matrix R[r][c] = m[c*4 + r] / s
        fun r(row: Int, col: Int) = m[col * 4 + row] / s
        // The face's forward axis (canonical +Z) in camera space is column 2.
        val fx = r(0, 2)
        val fy = r(1, 2)
        val fz = r(2, 2)
        val yaw = atan2(fx, fz)
        val pitch = asin(fy.coerceIn(-1.0, 1.0))
        // R = Ry(yaw) * Rx(phi) * Rz(roll) with phi = -pitch, so Rz = Rx(-phi) * Ry(-yaw) * R.
        val phi = -pitch
        val cy = cos(-yaw)
        val sy = sin(-yaw)
        val cx = cos(-phi)
        val sx = sin(-phi)
        // t = Ry(-yaw) * R (we only need the first column and the row we use afterwards)
        val c0 = doubleArrayOf(r(0, 0), r(1, 0), r(2, 0))
        val ry = doubleArrayOf(cy * c0[0] + sy * c0[2], c0[1], -sy * c0[0] + cy * c0[2])
        // Rx(-phi) * ry
        val rz = doubleArrayOf(ry[0], cx * ry[1] - sx * ry[2], sx * ry[1] + cx * ry[2])
        val roll = atan2(rz[1], rz[0])
        return Pose(
            yaw = Math.toDegrees(yaw),
            pitch = Math.toDegrees(pitch),
            roll = Math.toDegrees(roll),
            scale = s,
            tx = m[12].toDouble(),
            ty = m[13].toDouble(),
            tz = m[14].toDouble(),
        )
    }

    /** Builds a column-major matrix from angles in degrees (inverse of [poseOf]); used by tests and the smoother. */
    fun matrixOf(yawDeg: Double, pitchDeg: Double, rollDeg: Double, scale: Double, tx: Double, ty: Double, tz: Double): FloatArray {
        val ps = Math.toRadians(yawDeg)
        val ph = Math.toRadians(-pitchDeg)
        val th = Math.toRadians(rollDeg)
        val ry = arrayOf(doubleArrayOf(cos(ps), 0.0, sin(ps)), doubleArrayOf(0.0, 1.0, 0.0), doubleArrayOf(-sin(ps), 0.0, cos(ps)))
        val rx = arrayOf(doubleArrayOf(1.0, 0.0, 0.0), doubleArrayOf(0.0, cos(ph), -sin(ph)), doubleArrayOf(0.0, sin(ph), cos(ph)))
        val rz = arrayOf(doubleArrayOf(cos(th), -sin(th), 0.0), doubleArrayOf(sin(th), cos(th), 0.0), doubleArrayOf(0.0, 0.0, 1.0))
        val r = mul(mul(ry, rx), rz)
        val out = FloatArray(16)
        for (row in 0..2) for (col in 0..2) out[col * 4 + row] = (r[row][col] * scale).toFloat()
        out[12] = tx.toFloat()
        out[13] = ty.toFloat()
        out[14] = tz.toFloat()
        out[15] = 1f
        return out
    }

    private fun mul(a: Array<DoubleArray>, b: Array<DoubleArray>) =
        Array(3) { i -> DoubleArray(3) { j -> a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j] } }

    /** Unit quaternion (x, y, z, w) of the rotation part of a column-major similarity matrix. */
    fun quaternionOf(m: FloatArray): DoubleArray {
        val s = columnLength(m, 0).toDouble()
        fun r(row: Int, col: Int) = m[col * 4 + row] / s
        val m00 = r(0, 0); val m01 = r(0, 1); val m02 = r(0, 2)
        val m10 = r(1, 0); val m11 = r(1, 1); val m12 = r(1, 2)
        val m20 = r(2, 0); val m21 = r(2, 1); val m22 = r(2, 2)
        val trace = m00 + m11 + m22
        val q = DoubleArray(4)
        if (trace > 0) {
            val k = sqrt(trace + 1.0) * 2
            q[3] = 0.25 * k
            q[0] = (m21 - m12) / k
            q[1] = (m02 - m20) / k
            q[2] = (m10 - m01) / k
        } else if (m00 > m11 && m00 > m22) {
            val k = sqrt(1.0 + m00 - m11 - m22) * 2
            q[3] = (m21 - m12) / k
            q[0] = 0.25 * k
            q[1] = (m01 + m10) / k
            q[2] = (m02 + m20) / k
        } else if (m11 > m22) {
            val k = sqrt(1.0 + m11 - m00 - m22) * 2
            q[3] = (m02 - m20) / k
            q[0] = (m01 + m10) / k
            q[1] = 0.25 * k
            q[2] = (m12 + m21) / k
        } else {
            val k = sqrt(1.0 + m22 - m00 - m11) * 2
            q[3] = (m10 - m01) / k
            q[0] = (m02 + m20) / k
            q[1] = (m12 + m21) / k
            q[2] = 0.25 * k
        }
        return normalize(q)
    }

    fun normalize(q: DoubleArray): DoubleArray {
        val n = sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3])
        return if (n < 1e-12) doubleArrayOf(0.0, 0.0, 0.0, 1.0) else DoubleArray(4) { q[it] / n }
    }

    /** Column-major similarity matrix from a unit quaternion (x, y, z, w), uniform [scale] and translation. */
    fun matrixFrom(q: DoubleArray, scale: Double, tx: Double, ty: Double, tz: Double): FloatArray {
        val (x, y, z, w) = q
        val out = FloatArray(16)
        val r00 = 1 - 2 * (y * y + z * z); val r01 = 2 * (x * y - z * w); val r02 = 2 * (x * z + y * w)
        val r10 = 2 * (x * y + z * w); val r11 = 1 - 2 * (x * x + z * z); val r12 = 2 * (y * z - x * w)
        val r20 = 2 * (x * z - y * w); val r21 = 2 * (y * z + x * w); val r22 = 1 - 2 * (x * x + y * y)
        out[0] = (r00 * scale).toFloat(); out[1] = (r10 * scale).toFloat(); out[2] = (r20 * scale).toFloat()
        out[4] = (r01 * scale).toFloat(); out[5] = (r11 * scale).toFloat(); out[6] = (r21 * scale).toFloat()
        out[8] = (r02 * scale).toFloat(); out[9] = (r12 * scale).toFloat(); out[10] = (r22 * scale).toFloat()
        out[12] = tx.toFloat(); out[13] = ty.toFloat(); out[14] = tz.toFloat(); out[15] = 1f
        return out
    }

    /** Degrees to radians helper kept here so callers need no extra imports. */
    fun rad(deg: Double) = deg * PI / 180.0
}
