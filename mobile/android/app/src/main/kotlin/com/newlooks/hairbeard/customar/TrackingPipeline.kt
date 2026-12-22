package com.newlooks.hairbeard.customar

/** What MediaPipe reported for one face in one frame (nothing is invented: every field comes from the result). */
class RawFace(
    /** Interleaved x, y, z per landmark. x, y are normalised (0..1) in the upright, un-mirrored image; z is relative depth. */
    val landmarks: FloatArray,
    /** Blendshape name -> score (0..1). Empty when the model gave none. */
    val blendshapes: Map<String, Float>,
    /** The facial transformation matrix exactly as MediaPipe packed it (16 floats), or null. */
    val matrix: FloatArray?,
)

enum class TrackingStatus(val wire: String) {
    /** No face seen since the session started (or since it was lost). */
    SEARCHING("searching"),

    /** A face is in this frame. */
    TRACKING("tracking"),

    /** No face this frame but inside the grace period: the smoothed output keeps the last result. */
    HELD("held"),

    /** The face has been gone longer than the grace period; filters were reset. */
    LOST("lost"),
}

/** The result for one analysed frame. Raw and smoothed values are kept separate on purpose. */
class TrackingOutput(
    val status: TrackingStatus,
    /** A face was found in THIS frame. */
    val faceFound: Boolean,
    val rawLandmarks: FloatArray?,
    val rawBlendshapes: Map<String, Float>?,
    /** Column-major matrix from [PoseMath.normalizeMatrix]. */
    val rawMatrix: FloatArray?,
    val rawPose: PoseMath.Pose?,
    val smoothedLandmarks: FloatArray?,
    val smoothedBlendshapes: Map<String, Float>?,
    val smoothedMatrix: FloatArray?,
    val smoothedPose: PoseMath.Pose?,
)

/**
 * Turns the per-frame MediaPipe results into a stable stream: validates, normalises the matrix, derives the pose,
 * smooths with One Euro filters, and runs the face-lost grace period. Not thread-safe: call from one thread.
 */
class TrackingPipeline(private val config: TrackingConfig) {
    private var everFound = false
    private var lastSeenSec = 0.0
    private var lost = false
    private var last: TrackingOutput? = null

    /** Frames that carried a face but unusable numbers (non-finite landmarks). They are treated as "no face". */
    var invalidFrames = 0
        private set

    private val smoother = PoseSmoother(config)

    fun reset() {
        everFound = false
        lost = false
        last = null
        smoother.reset()
    }

    /** [timeSec] is a monotonic time in seconds (the frame's timestamp). [face] is null when no face was found. */
    fun process(timeSec: Double, face: RawFace?): TrackingOutput {
        val valid = face?.takeIf { isValid(it) }
        if (face != null && valid == null) invalidFrames++
        if (valid != null) {
            if (!everFound || lost) smoother.reset() // a returning face starts fresh: never glide from the old position
            everFound = true
            lost = false
            lastSeenSec = timeSec
            val matrix = PoseMath.normalizeMatrix(valid.matrix)
            val pose = matrix?.let { PoseMath.poseOf(it) }
            val smooth = if (config.smoothingEnabled) smoother.smooth(timeSec, valid.landmarks, valid.blendshapes, matrix) else null
            val out = TrackingOutput(
                status = TrackingStatus.TRACKING,
                faceFound = true,
                rawLandmarks = valid.landmarks,
                rawBlendshapes = valid.blendshapes,
                rawMatrix = matrix,
                rawPose = pose,
                // With smoothing off the "smoothed" channel equals the raw one, so consumers can always read it.
                smoothedLandmarks = smooth?.landmarks ?: valid.landmarks,
                smoothedBlendshapes = smooth?.blendshapes ?: valid.blendshapes,
                smoothedMatrix = smooth?.matrix ?: matrix,
                smoothedPose = (smooth?.matrix ?: matrix)?.let { PoseMath.poseOf(it) },
            )
            last = out
            return out
        }
        if (!everFound) return empty(TrackingStatus.SEARCHING)
        val held = (timeSec - lastSeenSec) * 1000.0 <= config.graceMs
        if (held && !lost) {
            val prev = last
            return TrackingOutput(
                status = TrackingStatus.HELD,
                faceFound = false,
                rawLandmarks = null,
                rawBlendshapes = null,
                rawMatrix = null,
                rawPose = null,
                smoothedLandmarks = prev?.smoothedLandmarks,
                smoothedBlendshapes = prev?.smoothedBlendshapes,
                smoothedMatrix = prev?.smoothedMatrix,
                smoothedPose = prev?.smoothedPose,
            )
        }
        if (!lost) {
            lost = true
            smoother.reset()
            last = null
        }
        return empty(TrackingStatus.LOST)
    }

    private fun empty(status: TrackingStatus) =
        TrackingOutput(status, false, null, null, null, null, null, null, null, null)

    private fun isValid(f: RawFace): Boolean = f.landmarks.isNotEmpty() && f.landmarks.size % 3 == 0 && f.landmarks.all { it.isFinite() }
}

/** The smoothed channel of one face. */
class Smoothed(val landmarks: FloatArray, val blendshapes: Map<String, Float>, val matrix: FloatArray?)

/** One Euro filtering of landmarks, blendshapes and the pose (rotation as a quaternion). */
class PoseSmoother(private val config: TrackingConfig) {
    private var landmarkFilters: Array<OneEuroFilter> = emptyArray()
    private val blendFilters = HashMap<String, OneEuroFilter>()
    private var tx = newFilter(config.translation)
    private var ty = newFilter(config.translation)
    private var tz = newFilter(config.translation)
    private var scale = newFilter(config.scale)
    private var quat = Array(4) { newFilter(config.rotation) }
    private var lastQuat: DoubleArray? = null

    private fun newFilter(p: EuroParams) = OneEuroFilter(p.minCutoff, p.beta, config.dCutoff)

    fun reset() {
        landmarkFilters = emptyArray()
        blendFilters.clear()
        tx = newFilter(config.translation); ty = newFilter(config.translation); tz = newFilter(config.translation)
        scale = newFilter(config.scale)
        quat = Array(4) { newFilter(config.rotation) }
        lastQuat = null
    }

    fun smooth(t: Double, landmarks: FloatArray, blendshapes: Map<String, Float>, matrix: FloatArray?): Smoothed {
        if (landmarkFilters.size != landmarks.size) {
            landmarkFilters = Array(landmarks.size) { newFilter(config.landmarks) }
        }
        val lm = FloatArray(landmarks.size) { landmarkFilters[it].filter(landmarks[it].toDouble(), t).toFloat() }
        val bs = HashMap<String, Float>(blendshapes.size)
        for ((name, score) in blendshapes) {
            val f = blendFilters.getOrPut(name) { newFilter(config.blendshapes) }
            bs[name] = f.filter(score.toDouble(), t).toFloat().coerceIn(0f, 1f)
        }
        var outMatrix: FloatArray? = null
        if (matrix != null) {
            var q = PoseMath.quaternionOf(matrix)
            val prev = lastQuat
            // q and -q are the same rotation: keep the sign continuous so the filter never sees a jump.
            if (prev != null && (q[0] * prev[0] + q[1] * prev[1] + q[2] * prev[2] + q[3] * prev[3]) < 0) q = DoubleArray(4) { -q[it] }
            val fq = PoseMath.normalize(DoubleArray(4) { quat[it].filter(q[it], t) })
            lastQuat = fq
            val s = scale.filter(PoseMath.poseOf(matrix).scale, t)
            outMatrix = PoseMath.matrixFrom(fq, s, tx.filter(matrix[12].toDouble(), t), ty.filter(matrix[13].toDouble(), t), tz.filter(matrix[14].toDouble(), t))
        }
        return Smoothed(lm, bs, outMatrix)
    }
}
