package com.newlooks.hairbeard.customar

/** One One-Euro parameter pair. */
data class EuroParams(val minCutoff: Double, val beta: Double)

/**
 * Tracking settings sent from Dart (`start`). Every value has a default so a missing key never breaks tracking.
 * The smoothing defaults are UNTUNED starting points: they must be tuned on a physical device.
 */
data class TrackingConfig(
    /** `cpu` (default until benchmarked on devices), `gpu` (falls back to CPU if it cannot be created) or `auto` (same as `gpu`). */
    val delegate: String = "cpu",
    /** Longest side, in pixels, of the analysed image (the camera is asked for the closest 4:3 size). */
    val analysisLongSide: Int = 640,
    val minFaceDetectionConfidence: Float = 0.5f,
    val minFacePresenceConfidence: Float = 0.5f,
    val minTrackingConfidence: Float = 0.5f,
    /** How long a missing face keeps the last smoothed result (status `held`) before the filters reset (status `lost`). */
    val graceMs: Long = 250,
    val smoothingEnabled: Boolean = true,
    val dCutoff: Double = 1.0,
    val landmarks: EuroParams = EuroParams(minCutoff = 1.0, beta = 8.0),
    val translation: EuroParams = EuroParams(minCutoff = 1.0, beta = 0.05),
    val rotation: EuroParams = EuroParams(minCutoff = 1.0, beta = 3.0),
    val scale: EuroParams = EuroParams(minCutoff = 1.0, beta = 0.01),
    val blendshapes: EuroParams = EuroParams(minCutoff = 2.0, beta = 4.0),
) {
    companion object {
        /** Reads the map the Dart side sends. Unknown keys are ignored, bad types fall back to the default. */
        @Suppress("UNCHECKED_CAST")
        fun fromMap(map: Map<*, *>?): TrackingConfig {
            val d = TrackingConfig()
            if (map == null) return d
            fun num(m: Map<*, *>?, k: String): Double? = (m?.get(k) as? Number)?.toDouble()
            fun euro(key: String, def: EuroParams): EuroParams {
                val m = map[key] as? Map<*, *>
                return EuroParams(num(m, "minCutoff") ?: def.minCutoff, num(m, "beta") ?: def.beta)
            }
            val delegate = (map["delegate"] as? String)?.lowercase()?.takeIf { it in setOf("cpu", "gpu", "auto") } ?: d.delegate
            return TrackingConfig(
                delegate = delegate,
                analysisLongSide = ((map["analysisLongSide"] as? Number)?.toInt() ?: d.analysisLongSide).coerceIn(240, 1280),
                minFaceDetectionConfidence = (num(map, "minFaceDetectionConfidence") ?: d.minFaceDetectionConfidence.toDouble()).toFloat().coerceIn(0f, 1f),
                minFacePresenceConfidence = (num(map, "minFacePresenceConfidence") ?: d.minFacePresenceConfidence.toDouble()).toFloat().coerceIn(0f, 1f),
                minTrackingConfidence = (num(map, "minTrackingConfidence") ?: d.minTrackingConfidence.toDouble()).toFloat().coerceIn(0f, 1f),
                graceMs = ((map["graceMs"] as? Number)?.toLong() ?: d.graceMs).coerceIn(0, 5000),
                smoothingEnabled = (map["smoothingEnabled"] as? Boolean) ?: d.smoothingEnabled,
                dCutoff = (num(map, "dCutoff") ?: d.dCutoff).coerceAtLeast(0.01),
                landmarks = euro("landmarks", d.landmarks),
                translation = euro("translation", d.translation),
                rotation = euro("rotation", d.rotation),
                scale = euro("scale", d.scale),
                blendshapes = euro("blendshapes", d.blendshapes),
            )
        }
    }
}
