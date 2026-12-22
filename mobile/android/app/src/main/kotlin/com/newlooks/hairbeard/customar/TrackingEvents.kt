package com.newlooks.hairbeard.customar

/** Per-frame numbers shown by the debug view. All measured natively; nothing here is estimated by the UI. */
class FrameStats(
    val cameraFps: Double,
    val trackerFps: Double,
    /** Time from the moment the frame reached the analyzer until MediaPipe returned the result (ms, smoothed). */
    val inferenceMs: Double,
    /** Frames dropped because the tracker was still busy with the previous one. */
    val droppedFrames: Long,
    val invalidFrames: Int,
)

/** Everything the camera told us about the analysed image. */
class FrameInfo(
    val timestampMs: Long,
    /** Upright analysed image size in pixels (after [rotationDegrees]). */
    val width: Int,
    val height: Int,
    val rotationDegrees: Int,
    val mirrored: Boolean,
    val facing: String,
)

/** Builds the `frame` event map sent over the EventChannel. The keys are the contract with the Dart parser. */
object TrackingEvents {
    const val SCHEMA_VERSION = 1

    fun frame(info: FrameInfo, out: TrackingOutput, stats: FrameStats, delegate: String, fullDetail: Boolean = true): Map<String, Any?> = mapOf(
        "type" to "frame",
        "schema" to SCHEMA_VERSION,
        "timestampMs" to info.timestampMs,
        "frameWidth" to info.width,
        "frameHeight" to info.height,
        "rotationDegrees" to info.rotationDegrees,
        "mirrored" to info.mirrored,
        "facing" to info.facing,
        "status" to out.status.wire,
        "faceFound" to out.faceFound,
        // MediaPipe's Face Landmarker returns no per-face confidence in its result; this stays null rather than a made-up number.
        "confidence" to null,
        "delegate" to delegate,
        // With fullDetail off (the normal camera) the big arrays stay native: the renderer already has them in-process.
        "raw" to channel(out.rawLandmarks.takeIf { fullDetail }, out.rawBlendshapes.takeIf { fullDetail }, out.rawMatrix, out.rawPose),
        "smoothed" to channel(out.smoothedLandmarks.takeIf { fullDetail }, out.smoothedBlendshapes.takeIf { fullDetail }, out.smoothedMatrix, out.smoothedPose),
        "stats" to mapOf(
            "cameraFps" to stats.cameraFps,
            "trackerFps" to stats.trackerFps,
            "inferenceMs" to stats.inferenceMs,
            "droppedFrames" to stats.droppedFrames,
            "invalidFrames" to stats.invalidFrames,
        ),
    )

    private fun channel(landmarks: FloatArray?, blend: Map<String, Float>?, matrix: FloatArray?, pose: PoseMath.Pose?): Map<String, Any?>? {
        if (landmarks == null && blend == null && matrix == null && pose == null) return null
        return mapOf(
            // FloatArray crosses the channel as a Float32List.
            "landmarks" to landmarks,
            "blendshapes" to blend,
            "matrix" to matrix,
            "pose" to pose?.let {
                mapOf(
                    "yaw" to it.yaw, "pitch" to it.pitch, "roll" to it.roll, "scale" to it.scale,
                    "tx" to it.tx, "ty" to it.ty, "tz" to it.tz,
                )
            },
        )
    }

    fun ready(delegate: String, requested: String, fellBack: Boolean) = mapOf(
        "type" to "ready", "schema" to SCHEMA_VERSION, "delegate" to delegate, "requestedDelegate" to requested, "delegateFellBack" to fellBack,
    )

    fun error(code: String, fatal: Boolean) = mapOf("type" to "error", "code" to code, "fatal" to fatal)
}
