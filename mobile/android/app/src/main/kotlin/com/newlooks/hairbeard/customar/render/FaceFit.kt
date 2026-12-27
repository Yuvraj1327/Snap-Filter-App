package com.newlooks.hairbeard.customar.render

import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import kotlin.math.tan

/**
 * Automatic fitting of a hairstyle / beard GLB to a tracked face (custom AR engine, phase 4). Pure maths (no Android or
 * Filament types), unit-tested on the JVM (FaceFitTest). There is no iOS twin yet (see docs/CUSTOM_AR_PROTOTYPE.md, iOS status).
 *
 * COORDINATE CHAIN (see docs/CUSTOM_AR_PROTOTYPE.md section 3):
 *
 *     p_camera[m] = 0.01 * M_face * ( o + S_user * (100 * k * p_model[m]) )
 *
 *  * `M_face`   MediaPipe's facial transformation matrix (canonical face in cm -> camera space in cm), column-major, with a
 *               uniform scale. Smoothed by the tracking pipeline.
 *  * `o`        [FitProfile.offsetCm]: where the model's origin (the middle of the reference skull) sits in the canonical face
 *               frame. FITTED per asset kind against MediaPipe's canonical face mesh (lens_studio/blender/canonical_fit.py).
 *  * `k`        [FitProfile.modelScale]: uniform head-size factor of the asset (1.0 = the reference head of the generator).
 *  * `S_user`   a per-user diagonal correction measured from the live landmarks ([ShapeAdapter]); identity until measured.
 *
 * Nothing here depends on screen coordinates. The model is a rigid child of the face frame, plus the user correction.
 */
internal object CanonicalFace {
    /** Landmark indices used by the fitter (MediaPipe face mesh topology). */
    const val NOSE_TIP = 1
    const val CHIN = 152
    const val CHEEK_L = 234
    const val CHEEK_R = 454

    /** The top of the forehead, where the hairline starts (the highest point of the face mesh). */
    const val FOREHEAD = 10

    /** Canonical positions in CENTIMETRES (canonical_face_model.obj, Apache-2.0). Face toward +Z, Y up, X to the face's right. */
    const val CHEEK_HALF_WIDTH_CM = 7.664182f
    const val CHIN_Y_CM = -9.403378f
    const val FOREHEAD_Y_CM = 8.261778f
    const val FOREHEAD_Z_CM = 4.481535f

    /** The 63 degree vertical field of view MediaPipe assumes for its pose matrix. */
    const val POSE_VFOV_DEG = 63.0
}

/** What a model needs to be fitted. Built from `assets/models/3d/fit.json` on the Dart side. */
internal data class FitProfile(
    /** `hair` or `beard`. */
    val kind: String,
    /** Canonical-frame position of the model origin, centimetres. */
    val offsetCm: FloatArray = floatArrayOf(0f, 0f, 0f),
    /** Uniform scale of the model relative to the reference head. */
    val modelScale: Float = 1f,
    /** Scale the model sideways to the measured face width. */
    val adaptWidth: Boolean = true,
    /** Stretch the model vertically so that its chin point lands on the measured chin (beards). */
    val adaptChin: Boolean = false,
    /** Model-space y (centimetres, negative) of the lowest point that should land on the chin. Only used with [adaptChin]. */
    val chinModelYCm: Float = -11.8f,
    /** Largest allowed deviation of the per-user factors from 1. */
    val adaptRange: Float = 0.10f,
    /**
     * Hair only: follow the measured forehead height, so the front of the hair sits on the user's own hairline (the model is
     * scaled vertically so that its hairline lands on the tracked top of the forehead), like [adaptChin] does for a beard.
     */
    val adaptHairline: Boolean = true,
    /** Name of the glTF morph target that opens the jaw, or null when the model has none. */
    val jawMorph: String? = null,
    /** Multiplier from the `jawOpen` blendshape (0..1) to the morph weight. */
    val jawGain: Float = 1.2f,
    /** Depth-only ellipsoid(s) that hide the part of the model behind the head. Model space, metres. */
    val occluders: List<Ellipsoid> = emptyList(),
) {
    override fun equals(other: Any?): Boolean = this === other
    override fun hashCode(): Int = System.identityHashCode(this)
}

internal data class Ellipsoid(val centerM: FloatArray, val radiiM: FloatArray, val minYM: Float = -1f, val scale: Float = 0.985f) {
    override fun equals(other: Any?): Boolean = this === other
    override fun hashCode(): Int = System.identityHashCode(this)
}

/** Per-user shape factors in the canonical face frame. */
internal data class ShapeFactors(val sx: Float, val sy: Float, val sz: Float) {
    companion object {
        val IDENTITY = ShapeFactors(1f, 1f, 1f)
    }
}

/** One frame's measurements of the user's face, in the canonical frame (cm). [foreheadYCm] is NaN when it could not be measured. */
internal data class FaceMeasure(val halfWidthCm: Float, val chinYCm: Float, val foreheadYCm: Float = Float.NaN)

internal object FaceFit {
    /**
     * Unprojects the normalised landmark [index] (x, y in 0..1 of the upright image, z relative depth in the scale of x) to a
     * point in the CANONICAL face frame, using the pose matrix [m] (column-major, cm) and MediaPipe's 63 degree vertical FOV.
     * Returns null when the pose is degenerate. [aspect] is imageWidth / imageHeight of the analysed upright image.
     */
    fun landmarkInCanonical(landmarks: FloatArray, index: Int, m: FloatArray, aspect: Float, vfovDeg: Double = CanonicalFace.POSE_VFOV_DEG): FloatArray? {
        if (index * 3 + 2 >= landmarks.size) return null
        val tz = m[14]
        val d0 = -tz // distance of the canonical origin from the camera plane (cm); the camera looks down -Z
        if (!(d0 > 1f)) return null
        val tanV = tan(Math.toRadians(vfovDeg / 2)).toFloat()
        val tanH = tanV * aspect
        val xn = landmarks[index * 3]
        val yn = landmarks[index * 3 + 1]
        val zn = landmarks[index * 3 + 2]
        // MediaPipe's z uses roughly the scale of x (fraction of the image width at the face's depth); smaller = closer.
        val d = d0 + zn * (2f * tanH * d0)
        if (!(d > 1f)) return null
        val cx = (2f * xn - 1f) * tanH * d
        val cy = (1f - 2f * yn) * tanV * d
        val cz = -d
        // M = [sR | t]  =>  p_canonical = R^T (p - t) / s
        val s = sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2])
        if (!(s > 1e-4f)) return null
        val px = cx - m[12]
        val py = cy - m[13]
        val pz = cz - m[14]
        val inv = 1f / (s * s)
        return floatArrayOf(
            (m[0] * px + m[1] * py + m[2] * pz) * inv,
            (m[4] * px + m[5] * py + m[6] * pz) * inv,
            (m[8] * px + m[9] * py + m[10] * pz) * inv,
        )
    }

    /** Face half-width and chin height in the canonical frame, or null if a landmark could not be unprojected. */
    fun measure(landmarks: FloatArray, m: FloatArray, aspect: Float): FaceMeasure? {
        val l = landmarkInCanonical(landmarks, CanonicalFace.CHEEK_L, m, aspect) ?: return null
        val r = landmarkInCanonical(landmarks, CanonicalFace.CHEEK_R, m, aspect) ?: return null
        val chin = landmarkInCanonical(landmarks, CanonicalFace.CHIN, m, aspect) ?: return null
        val half = abs(r[0] - l[0]) / 2f
        if (!half.isFinite() || !chin[1].isFinite()) return null
        // The forehead is optional: a model that does not use it (a beard) must not lose its measurement because of it.
        val forehead = landmarkInCanonical(landmarks, CanonicalFace.FOREHEAD, m, aspect)?.get(1)?.takeIf { it.isFinite() } ?: Float.NaN
        return FaceMeasure(half, chin[1], forehead)
    }

    /** Turns raw measurements into the user factors for [profile], clamped to its range. */
    fun factors(profile: FitProfile, measure: FaceMeasure?): ShapeFactors {
        if (measure == null) return ShapeFactors.IDENTITY
        val range = profile.adaptRange
        fun clampF(v: Float) = v.coerceIn(1f - range, 1f + range)
        val wr = if (profile.adaptWidth) clampF(measure.halfWidthCm / CanonicalFace.CHEEK_HALF_WIDTH_CM) else 1f
        return if (profile.adaptChin) {
            val denom = -profile.chinModelYCm * profile.modelScale
            val sy = if (denom > 1e-3f) clampF((profile.offsetCm[1] - measure.chinYCm) / denom) else 1f
            ShapeFactors(wr, sy, (wr + sy) / 2f)
        } else {
            // Hair: the head's depth follows its width. Its height follows the forehead: the model's hairline sits at the template
            // forehead height, and is scaled about the model origin so that it lands on the measured one (clamped like the others).
            // The top of the skull itself is not tracked, so it only moves with that scaling.
            val denom = CanonicalFace.FOREHEAD_Y_CM - profile.offsetCm[1]
            val sy = if (profile.adaptHairline && measure.foreheadYCm.isFinite() && denom > 1e-3f) {
                clampF((measure.foreheadYCm - profile.offsetCm[1]) / denom)
            } else {
                1f
            }
            ShapeFactors(wr, sy, wr)
        }
    }

    /**
     * Model-to-camera matrix in METRES (column-major) for a model with [profile] on a face with pose [m] (cm).
     * `0.01 * M * Tr(o) * Diag(S) * Scale(100 k)`; the 100 and 0.01 cancel for the linear part, so only the translation is
     * divided by 100.
     */
    fun modelMatrixMetres(m: FloatArray, profile: FitProfile, f: ShapeFactors): FloatArray {
        val k = profile.modelScale
        val a = FloatArray(16)
        a[0] = f.sx * 100f * k
        a[5] = f.sy * 100f * k
        a[10] = f.sz * 100f * k
        a[12] = profile.offsetCm[0]
        a[13] = profile.offsetCm[1]
        a[14] = profile.offsetCm[2]
        a[15] = 1f
        val out = RenderMath.multiply(m, a)
        for (i in 0 until 3) {
            out[i] *= 0.01f
            out[4 + i] *= 0.01f
            out[8 + i] *= 0.01f
            out[12 + i] *= 0.01f
        }
        return out
    }

    /**
     * Vertical field of view (degrees) of the part of the analysed image that the preview shows. The preview fills the view
     * ("cover": scale until both sides are covered, crop the overflow around the centre), so when the view is narrower than
     * the image the full height is visible and when it is wider the top and bottom are cropped.
     */
    fun visibleVfovDeg(imageW: Int, imageH: Int, viewW: Int, viewH: Int, poseVfovDeg: Double = CanonicalFace.POSE_VFOV_DEG): Double {
        if (imageW <= 0 || imageH <= 0 || viewW <= 0 || viewH <= 0) return poseVfovDeg
        val scale = max(viewW.toDouble() / imageW, viewH.toDouble() / imageH)
        val visibleH = viewH / scale // image pixels visible vertically
        val tanHalf = tan(Math.toRadians(poseVfovDeg / 2)) * (visibleH / imageH)
        return Math.toDegrees(2 * atan(tanHalf))
    }

    /** Jaw-open morph weight (0..1) from the MediaPipe `jawOpen` blendshape score. */
    fun jawWeight(jawOpen: Float?, gain: Float): Float = min(1f, max(0f, (jawOpen ?: 0f) * gain))

    /**
     * Projects a model-space point to normalised view coordinates (0..1, origin top-left, un-mirrored) for debug drawing.
     * [matrix] is the model-to-camera matrix; the camera looks down -Z. Returns null for points behind the camera.
     */
    fun projectToView(matrix: FloatArray, x: Float, y: Float, z: Float, vfovDeg: Double, viewAspect: Float): FloatArray? {
        val cx = matrix[0] * x + matrix[4] * y + matrix[8] * z + matrix[12]
        val cy = matrix[1] * x + matrix[5] * y + matrix[9] * z + matrix[13]
        val cz = matrix[2] * x + matrix[6] * y + matrix[10] * z + matrix[14]
        if (cz > -1e-3f) return null
        val tanV = tan(Math.toRadians(vfovDeg / 2)).toFloat()
        val ndcX = cx / (-cz * tanV * viewAspect)
        val ndcY = cy / (-cz * tanV)
        return floatArrayOf((ndcX + 1f) / 2f, (1f - ndcY) / 2f)
    }
}

/**
 * Smooths the per-user shape measurements: they are noisy (landmark depth is the weakest output of the model), so the factors
 * follow an exponential average and only update while the head faces the camera (yaw and pitch small), because a turned
 * head makes the width and chin measurements unreliable. Not thread-safe (render thread).
 */
/**
 * Up/down head pitch beyond which the chin and hairline are not measured. On the 9-angle reference (docs/face_angle_qa) the chin
 * factor was 1.10 facing the camera but 1.41 at an estimated pitch of -19deg (and 0.84 looking up): the vertical landmark depth is
 * not reliable once the head tips, and the 25deg gate let that bias in, stretching the beard past the chin.
 */
internal const val MAX_ADAPT_PITCH_DEG = 12f

internal class ShapeAdapter(private val timeConstantMs: Float = 600f, private val maxAbsYawDeg: Float = 22f, private val maxAbsPitchDeg: Float = MAX_ADAPT_PITCH_DEG) {
    private var halfWidth = Float.NaN
    private var chinY = Float.NaN
    private var foreheadY = Float.NaN
    var samples = 0
        private set

    fun reset() {
        halfWidth = Float.NaN
        chinY = Float.NaN
        foreheadY = Float.NaN
        samples = 0
    }

    fun update(measure: FaceMeasure?, yawDeg: Float, pitchDeg: Float, dtMs: Float) {
        if (measure == null || abs(yawDeg) > maxAbsYawDeg || abs(pitchDeg) > maxAbsPitchDeg) return
        samples++
        if (halfWidth.isNaN()) {
            halfWidth = measure.halfWidthCm
            chinY = measure.chinYCm
            foreheadY = measure.foreheadYCm
            return
        }
        val a = 1f - kotlin.math.exp(-dtMs.coerceIn(1f, 200f) / timeConstantMs)
        halfWidth += (measure.halfWidthCm - halfWidth) * a
        chinY += (measure.chinYCm - chinY) * a
        if (measure.foreheadYCm.isFinite()) {
            foreheadY = if (foreheadY.isNaN()) measure.foreheadYCm else foreheadY + (measure.foreheadYCm - foreheadY) * a
        }
    }

    /** The smoothed measurement, or null until a usable frame was seen. */
    fun current(): FaceMeasure? = if (halfWidth.isNaN()) null else FaceMeasure(halfWidth, chinY, foreheadY)
}
