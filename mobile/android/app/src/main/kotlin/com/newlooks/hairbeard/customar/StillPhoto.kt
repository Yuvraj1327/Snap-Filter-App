package com.newlooks.hairbeard.customar

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.SystemClock
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import java.io.File
import java.io.FileOutputStream

/**
 * Pure arithmetic for turning a gallery photo into an upright, bounded image (JVM-testable; no Android types).
 *
 * A photo from the gallery is not what the tracker needs: it can be 12 megapixels and its pixels are stored "sideways" with an EXIF
 * flag saying how to turn it. The tracker and the renderer both work on the UPRIGHT image (see [UprightFrame]), so the photo is
 * turned and shrunk once, saved, and that file is used for everything: tracking, display and the saved preview.
 */
internal object StillPhotoMath {
    /** The longest side after shrinking: enough for a sharp saved preview, small enough to analyse quickly and keep in memory. */
    const val MAX_LONG_SIDE = 1600

    /** EXIF orientation as the operations that make the stored pixels upright: rotate clockwise first, then flip. */
    data class Upright(val rotationDegrees: Int, val flipHorizontal: Boolean, val flipVertical: Boolean) {
        val swapsAxes: Boolean get() = rotationDegrees == 90 || rotationDegrees == 270
    }

    fun uprightFor(exifOrientation: Int): Upright = when (exifOrientation) {
        2 -> Upright(0, flipHorizontal = true, flipVertical = false)
        3 -> Upright(180, false, false)
        4 -> Upright(0, flipHorizontal = false, flipVertical = true)
        5 -> Upright(270, flipHorizontal = true, flipVertical = false)
        6 -> Upright(90, false, false)
        7 -> Upright(90, flipHorizontal = true, flipVertical = false)
        8 -> Upright(270, false, false)
        else -> Upright(0, false, false) // 1 (normal), 0 (undefined) and anything unknown
    }

    /** Size of a [width] x [height] image shrunk (never enlarged) so that its longest side is at most [maxLongSide]. */
    fun fitLongSide(width: Int, height: Int, maxLongSide: Int = MAX_LONG_SIDE): Pair<Int, Int> {
        require(width > 0 && height > 0) { "empty image" }
        val long = maxOf(width, height)
        if (long <= maxLongSide) return width to height
        val k = maxLongSide.toDouble() / long
        return maxOf(1, Math.round(width * k).toInt()) to maxOf(1, Math.round(height * k).toInt())
    }

    /** The largest power-of-two `inSampleSize` that still leaves the decoded image at least [maxLongSide] on its longest side. */
    fun sampleSizeFor(width: Int, height: Int, maxLongSide: Int = MAX_LONG_SIDE): Int {
        var sample = 1
        val long = maxOf(width, height)
        while (long / (sample * 2) >= maxLongSide) sample *= 2
        return sample
    }
}

/** An upright, bounded copy of a gallery photo, written to the app's cache. */
internal class PreparedStill(val path: String, val width: Int, val height: Int, val bitmap: Bitmap)

internal object StillPhoto {
    /** Decodes [source], turns it upright, shrinks it and writes it as a JPEG under [outDir]. Null when it cannot be read. */
    fun prepare(source: File, outDir: File): PreparedStill? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(source.path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        val opts = BitmapFactory.Options().apply {
            inSampleSize = StillPhotoMath.sampleSizeFor(bounds.outWidth, bounds.outHeight)
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = BitmapFactory.decodeFile(source.path, opts) ?: return null
        val exif = try {
            ExifInterface(source.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        } catch (_: Throwable) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val up = StillPhotoMath.uprightFor(exif)
        val (w, h) = StillPhotoMath.fitLongSide(
            if (up.swapsAxes) decoded.height else decoded.width,
            if (up.swapsAxes) decoded.width else decoded.height,
        )
        val m = Matrix()
        if (up.rotationDegrees != 0) m.postRotate(up.rotationDegrees.toFloat())
        if (up.flipHorizontal) m.postScale(-1f, 1f)
        if (up.flipVertical) m.postScale(1f, -1f)
        val srcW = if (up.swapsAxes) decoded.height else decoded.width
        val k = w.toFloat() / srcW
        if (k != 1f) m.postScale(k, k)
        val upright = try {
            Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, m, true)
        } catch (_: Throwable) {
            return null
        }
        // createBitmap returns the source itself when the matrix is the identity: only recycle a different one.
        if (upright !== decoded) decoded.recycle()
        val out = File(outDir, "customar_still_${System.currentTimeMillis()}.jpg")
        return try {
            FileOutputStream(out).use { upright.compress(Bitmap.CompressFormat.JPEG, 94, it) }
            PreparedStill(out.absolutePath, upright.width, upright.height, upright)
        } catch (_: Throwable) {
            null
        }
    }
}

/**
 * Finds the face in ONE still image with the same MediaPipe model as the live camera, in IMAGE mode (no tracking between frames,
 * no smoothing: a photo does not move). The result goes through the same [TrackingPipeline] as a live frame, so a still photo is fed
 * to the renderer exactly like a camera frame: same validation, same matrix normalisation, same fitting maths.
 *
 * Touches MediaPipe classes: only create it on Android 9+ (see FaceTrackingPlugin.MIN_SDK).
 */
internal class StillFaceTracker(context: Context, modelAssetPath: String) {
    private val landmarker: FaceLandmarker = FaceLandmarker.createFromOptions(
        context,
        FaceLandmarker.FaceLandmarkerOptions.builder()
            .setBaseOptions(BaseOptions.builder().setModelAssetPath(modelAssetPath).setDelegate(Delegate.CPU).build())
            .setRunningMode(RunningMode.IMAGE)
            .setNumFaces(1)
            .setMinFaceDetectionConfidence(0.5f)
            .setMinFacePresenceConfidence(0.5f)
            .setOutputFaceBlendshapes(true)
            .setOutputFacialTransformationMatrixes(true)
            .build(),
    )

    /** The face in the UPRIGHT [bitmap] as a renderer sample, or null when there is no (usable) face. */
    fun detect(bitmap: Bitmap): TrackingSample? {
        val result = landmarker.detect(BitmapImageBuilder(bitmap).build())
        val points = result.faceLandmarks().firstOrNull()?.takeIf { it.isNotEmpty() } ?: return null
        val flat = FloatArray(points.size * 3)
        for ((i, p) in points.withIndex()) {
            flat[i * 3] = p.x()
            flat[i * 3 + 1] = p.y()
            flat[i * 3 + 2] = p.z()
        }
        val blend = HashMap<String, Float>()
        result.faceBlendshapes().orElse(null)?.firstOrNull()?.forEach { blend[it.categoryName()] = it.score() }
        val matrix = result.facialTransformationMatrixes().orElse(null)?.firstOrNull()
        val out = TrackingPipeline(TrackingConfig(smoothingEnabled = false)).process(0.0, RawFace(flat, blend, matrix))
        if (out.status != TrackingStatus.TRACKING || out.smoothedMatrix == null) return null
        val now = SystemClock.elapsedRealtimeNanos()
        return TrackingSample(
            timestampMs = 0L,
            arrivalNs = now,
            resultNs = now,
            status = TrackingStatus.TRACKING,
            faceFound = true,
            matrix = out.smoothedMatrix,
            landmarks = out.smoothedLandmarks,
            blendshapes = out.smoothedBlendshapes,
            frameWidth = bitmap.width,
            frameHeight = bitmap.height,
            mirrored = false,
        )
    }

    fun close() {
        try {
            landmarker.close()
        } catch (_: Throwable) {
        }
    }
}
