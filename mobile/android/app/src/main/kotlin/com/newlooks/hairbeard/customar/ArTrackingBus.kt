package com.newlooks.hairbeard.customar

import android.graphics.Bitmap
import androidx.camera.view.PreviewView
import java.lang.ref.WeakReference

/** One analysed frame's smoothed result, handed in-process from the tracker to the renderer (no channel, no copy of pixels). */
class TrackingSample(
    val timestampMs: Long,
    /** `SystemClock.elapsedRealtimeNanos()` when the frame reached the analyzer. */
    val arrivalNs: Long,
    /** The same clock when MediaPipe returned the result. */
    val resultNs: Long,
    val status: TrackingStatus,
    val faceFound: Boolean,
    /** Smoothed facial transformation matrix (column-major, centimetres), null when there is no face. */
    val matrix: FloatArray?,
    /** Smoothed normalised landmarks (x, y, z interleaved), or null. */
    val landmarks: FloatArray?,
    /** Smoothed blendshape scores, or null. */
    val blendshapes: Map<String, Float>?,
    /** Upright analysed image size in pixels. */
    val frameWidth: Int,
    val frameHeight: Int,
    val mirrored: Boolean,
)

/**
 * In-process link between the tracking session (phase 2) and the renderer (phase 3/4). The tracker publishes, the renderer
 * subscribes; either side can be absent. There is still exactly one camera session: this only moves results.
 */
object ArTrackingBus {
    @Volatile
    var listener: ((TrackingSample) -> Unit)? = null

    fun publish(sample: TrackingSample) {
        listener?.invoke(sample)
    }
}

/** The live views of the current session, needed to build the composited photo. Held weakly: the views own themselves. */
object ArViews {
    private var preview = WeakReference<PreviewView>(null)

    @Synchronized
    fun setPreview(view: PreviewView?) {
        preview = WeakReference(view)
    }

    /** What the camera preview shows right now (cover-fitted, mirrored like the screen), or null when there is none. */
    fun previewBitmap(): Bitmap? = synchronized(this) { preview.get() }?.bitmap
}
