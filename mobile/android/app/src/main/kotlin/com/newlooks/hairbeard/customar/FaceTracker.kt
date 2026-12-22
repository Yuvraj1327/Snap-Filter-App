package com.newlooks.hairbeard.customar

import android.content.Context
import android.graphics.Bitmap
import android.util.Log
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.ImageProcessingOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarkerResult

/**
 * Thin wrapper around MediaPipe's FaceLandmarker in LIVE_STREAM mode: one face, landmarks + blendshapes + facial
 * transformation matrix. Inference runs entirely on-device from the bundled model; there is no network access.
 *
 * Delegate policy: `cpu` unless the caller asks for `gpu`/`auto`; if the GPU delegate cannot be created the tracker falls
 * back to the CPU one and reports it ([fellBack]). GPU stability on real devices is NOT yet verified.
 */
internal class FaceTracker(
    context: Context,
    modelAssetPath: String,
    private val config: TrackingConfig,
    private val onResult: (timestampMs: Long, face: RawFace?) -> Unit,
    private val onError: (code: String) -> Unit,
) {
    private var landmarker: FaceLandmarker? = null

    /** `cpu` or `gpu`: what is actually running. */
    var activeDelegate: String = "cpu"
        private set
    var fellBack = false
        private set

    init {
        val wantGpu = config.delegate == "gpu" || config.delegate == "auto"
        if (wantGpu) {
            landmarker = tryCreate(context, modelAssetPath, Delegate.GPU)
            if (landmarker != null) activeDelegate = "gpu" else fellBack = true
        }
        if (landmarker == null) {
            // Not caught here: a CPU failure is fatal for tracking and the session reports it.
            landmarker = create(context, modelAssetPath, Delegate.CPU)
            activeDelegate = "cpu"
        }
    }

    private fun tryCreate(context: Context, path: String, delegate: Delegate): FaceLandmarker? = try {
        create(context, path, delegate)
    } catch (e: Throwable) {
        // Only the class name is logged: messages can carry paths.
        Log.w(TAG, "GPU delegate unavailable (${e.javaClass.simpleName}); using CPU")
        null
    }

    private fun create(context: Context, path: String, delegate: Delegate): FaceLandmarker {
        val base = BaseOptions.builder().setModelAssetPath(path).setDelegate(delegate).build()
        val options = FaceLandmarker.FaceLandmarkerOptions.builder()
            .setBaseOptions(base)
            .setRunningMode(RunningMode.LIVE_STREAM)
            .setNumFaces(1)
            .setMinFaceDetectionConfidence(config.minFaceDetectionConfidence)
            .setMinFacePresenceConfidence(config.minFacePresenceConfidence)
            .setMinTrackingConfidence(config.minTrackingConfidence)
            .setOutputFaceBlendshapes(true)
            .setOutputFacialTransformationMatrixes(true)
            .setResultListener { result, _ -> deliver(result) }
            .setErrorListener { e -> onError(e.javaClass.simpleName) }
            .build()
        return FaceLandmarker.createFromOptions(context, options)
    }

    /**
     * Submits one frame. The bitmap must already be UPRIGHT (the session rotates it, see `UprightFrame`) and [rotationDegrees] 0:
     * letting MediaPipe rotate returned landmarks and a pose in a frame turned by 90 degrees (verified on a real face, phase 4).
     */
    fun detectAsync(bitmap: Bitmap, rotationDegrees: Int, timestampMs: Long) {
        val lm = landmarker ?: return
        val options = ImageProcessingOptions.builder().setRotationDegrees(rotationDegrees).build()
        lm.detectAsync(BitmapImageBuilder(bitmap).build(), options, timestampMs)
    }

    private fun deliver(result: FaceLandmarkerResult) {
        val faces = result.faceLandmarks()
        if (faces.isEmpty() || faces[0].isEmpty()) {
            onResult(result.timestampMs(), null)
            return
        }
        val points = faces[0]
        val flat = FloatArray(points.size * 3)
        for ((i, p) in points.withIndex()) {
            flat[i * 3] = p.x()
            flat[i * 3 + 1] = p.y()
            flat[i * 3 + 2] = p.z()
        }
        val blend = HashMap<String, Float>()
        result.faceBlendshapes().orElse(null)?.firstOrNull()?.forEach { blend[it.categoryName()] = it.score() }
        val matrix = result.facialTransformationMatrixes().orElse(null)?.firstOrNull()
        onResult(result.timestampMs(), RawFace(flat, blend, matrix))
    }

    fun close() {
        try {
            landmarker?.close()
        } catch (e: Throwable) {
            Log.w(TAG, "close failed: ${e.javaClass.simpleName}")
        }
        landmarker = null
    }

    companion object {
        private const val TAG = "FaceTracker"
    }
}
