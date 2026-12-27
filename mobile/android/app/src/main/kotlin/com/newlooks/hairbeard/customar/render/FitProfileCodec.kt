package com.newlooks.hairbeard.customar.render

import kotlin.math.abs

/** Reads the `fit` map that Dart sends with `loadModel` (from assets/models/3d/fit.json). Pure, unit-tested. */
internal object FitProfileCodec {
    /** Returns null when [map] is null or not usable, so a bad profile can never reach the renderer half-parsed. */
    fun fromMap(map: Map<*, *>?): FitProfile? {
        if (map == null) return null
        val kind = (map["kind"] as? String)?.lowercase()
        if (kind != "hair" && kind != "beard") return null
        val offset = vec(map["offsetCm"], 3) ?: return null
        val scale = (map["modelScale"] as? Number)?.toFloat() ?: 1f
        if (!(scale in 0.2f..5f)) return null
        val occluders = mutableListOf<Ellipsoid>()
        val raw = map["occluders"]
        if (raw is List<*>) {
            for (o in raw) {
                val m = o as? Map<*, *> ?: return null
                val c = vec(m["centerM"], 3) ?: return null
                val r = vec(m["radiiM"], 3) ?: return null
                if (r.any { !(it > 0.001f && it < 1f) }) return null
                occluders.add(
                    Ellipsoid(
                        centerM = c,
                        radiiM = r,
                        minYM = (m["minYM"] as? Number)?.toFloat() ?: -1f,
                        scale = ((m["scale"] as? Number)?.toFloat() ?: 0.985f).coerceIn(0.5f, 1.2f),
                    ),
                )
            }
        }
        // A hairstyle's own occluder is a skull cut off at the eyes. Hair that hangs behind the cheeks, nose and mouth (the back and
        // sides of the head) then has nothing in front of it and is drawn ACROSS the face as a black wedge. The lower face is a volume
        // too: add it unless the profile already covers it, or turns it off ("lowerFaceOccluder": false).
        if (kind == "hair" && (map["lowerFaceOccluder"] as? Boolean) != false && occluders.isNotEmpty() &&
            occluders.none { reachesLowerFace(it, offset, scale) }
        ) {
            occluders.add(lowerFaceFor(offset, scale))
        }
        // The ears stick out of the skull occluder, so in profile the hair cap and cards draw (semi-transparently) over the real ear as
        // speckles. Two small depth-only volumes at the authoring head's ears keep the ear clear. Off with "earOccluders": false.
        if (kind == "hair" && (map["earOccluders"] as? Boolean) != false && occluders.isNotEmpty() &&
            occluders.none { isEar(it) }
        ) {
            occluders.addAll(earOccluders())
        }
        // Fringe and sideburn cards hang a couple of centimetres in front of the face. Seen from below (head tilted back) they
        // project across the brows and eyes as a black bar. A depth-only slab over the eyes and cheeks keeps them off the eyes.
        // Off with "eyeClearOccluder": false.
        if (kind == "hair" && (map["eyeClearOccluder"] as? Boolean) != false && occluders.isNotEmpty() &&
            occluders.none { isEyeBand(it) }
        ) {
            occluders.add(eyeBand())
        }
        return FitProfile(
            kind = kind,
            offsetCm = offset,
            modelScale = scale,
            adaptWidth = (map["adaptWidth"] as? Boolean) ?: true,
            adaptChin = (map["adaptChin"] as? Boolean) ?: (kind == "beard"),
            chinModelYCm = (map["chinModelYCm"] as? Number)?.toFloat() ?: -11.8f,
            adaptRange = ((map["adaptRange"] as? Number)?.toFloat() ?: 0.10f).coerceIn(0f, 0.3f),
            adaptHairline = (map["adaptHairline"] as? Boolean) ?: true,
            jawMorph = (map["jawMorph"] as? String)?.takeIf { it.isNotBlank() },
            jawGain = ((map["jawGain"] as? Number)?.toFloat() ?: 1.2f).coerceIn(0f, 4f),
            occluders = occluders,
        )
    }

    /** The lower face in MediaPipe's canonical face frame (centimetres / metres): the same volume the beard occluder describes. */
    private const val LOWER_FACE_CENTER_Y_CM = -1.55f
    private const val LOWER_FACE_CENTER_Z_CM = -2.7f
    private val LOWER_FACE_RADII_M = floatArrayOf(0.071f, 0.078f, 0.088f)

    /** Where the chin is, in the face frame: an occluder whose lowest point is at or below this much (cm) already covers the jaw. */
    private const val COVERS_LOWER_FACE_Y_CM = -6f

    /** The lowest point of [e] in the face frame (cm) for a model with origin [offsetCm] and size [k]. */
    private fun bottomInFaceCm(e: Ellipsoid, offsetCm: FloatArray, k: Float): Float {
        val bottomM = maxOf(e.centerM[1] - e.radiiM[1] * e.scale, e.minYM)
        return offsetCm[1] + 100f * k * bottomM
    }

    fun reachesLowerFace(e: Ellipsoid, offsetCm: FloatArray, k: Float): Boolean = bottomInFaceCm(e, offsetCm, k) <= COVERS_LOWER_FACE_Y_CM

    /** The lower-face ellipsoid in MODEL coordinates (the model origin sits at [offsetCm] in the face frame, the model is scaled by [k]). */
    fun lowerFaceFor(offsetCm: FloatArray, k: Float): Ellipsoid = Ellipsoid(
        centerM = floatArrayOf(
            (0f - offsetCm[0]) / 100f / k,
            (LOWER_FACE_CENTER_Y_CM - offsetCm[1]) / 100f / k,
            (LOWER_FACE_CENTER_Z_CM - offsetCm[2]) / 100f / k,
        ),
        radiiM = floatArrayOf(LOWER_FACE_RADII_M[0] / k, LOWER_FACE_RADII_M[1] / k, LOWER_FACE_RADII_M[2] / k),
        minYM = -1f,
        scale = 0.985f,
    )

    /** Ear volumes in HAIR-MODEL coordinates (metres): authoring-head ears (lens_studio/blender/generate_filters.py), widened and enlarged to cover the real ear. */
    fun earOccluders(): List<Ellipsoid> = listOf(1f, -1f).map { side ->
        Ellipsoid(centerM = floatArrayOf(side * EAR_X_M, EAR_Y_M, EAR_Z_M), radiiM = floatArrayOf(EAR_RX_M, EAR_RY_M, EAR_RZ_M), minYM = -1f, scale = 1f)
    }

    /** Eye-and-cheek slab in HAIR-MODEL coordinates (metres), brows to cheeks (the authoring-head eyes sit at y 0.012, z 0.083); wide enough to catch the sideburn cards that streak down the cheeks. Found with docs/face_angle_qa/sim_render.py. */
    fun eyeBand(): Ellipsoid = Ellipsoid(
        centerM = floatArrayOf(0f, EYE_Y_M, EYE_Z_M),
        radiiM = floatArrayOf(EYE_RX_M, EYE_RY_M, EYE_RZ_M),
        minYM = -1f,
        scale = 1f,
    )

    private const val EYE_Y_M = -0.01f
    private const val EYE_Z_M = 0.09f
    private const val EYE_RX_M = 0.085f
    private const val EYE_RY_M = 0.05f
    private const val EYE_RZ_M = 0.05f

    private fun isEyeBand(e: Ellipsoid): Boolean = abs(e.centerM[1] - EYE_Y_M) < 0.001f && abs(e.centerM[2] - EYE_Z_M) < 0.001f && e.radiiM[1] < 0.06f && e.radiiM[0] > 0.06f

    private fun isEar(e: Ellipsoid): Boolean = abs(abs(e.centerM[0]) - EAR_X_M) < 0.002f && abs(e.centerM[1] - EAR_Y_M) < 0.002f && e.radiiM[0] < 0.03f

    private const val EAR_X_M = 0.076f
    private const val EAR_Y_M = -0.012f
    private const val EAR_Z_M = -0.004f
    private const val EAR_RX_M = 0.016f
    private const val EAR_RY_M = 0.0364f
    private const val EAR_RZ_M = 0.0208f

    private fun vec(value: Any?, n: Int): FloatArray? {
        val f = toFloatArray(value) ?: return null
        return if (f.size == n && f.all { it.isFinite() }) f else null
    }
}
