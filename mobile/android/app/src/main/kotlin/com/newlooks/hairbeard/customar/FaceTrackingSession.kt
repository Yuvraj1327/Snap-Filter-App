package com.newlooks.hairbeard.customar

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.util.Size
import androidx.camera.core.AspectRatio
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

/**
 * One live tracking session: CameraX (Preview + ImageAnalysis) -> MediaPipe FaceLandmarker -> [TrackingPipeline] -> events.
 *
 * Threads: CameraX delivers frames on [analysisExecutor]; MediaPipe calls back on its own thread, where the pipeline runs;
 * the Flutter event is posted to the main thread, coalesced so a slow UI only ever sees the newest result.
 * Nothing here blocks the main thread except binding the camera.
 *
 * Exactly one session may exist; it holds [ArSessionRegistry.FACE_TRACKING] for its whole life.
 */
internal class FaceTrackingSession(
    private val activity: Activity,
    private val modelAssetPath: String,
    private val config: TrackingConfig,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    private val main = Handler(Looper.getMainLooper())
    private val loader = Executors.newSingleThreadExecutor { r -> Thread(r, "face-tracker-loader") }
    private val analysisExecutor = Executors.newSingleThreadExecutor { r -> Thread(r, "face-tracker-analysis") }

    @Volatile private var generation = 0
    @Volatile private var running = false

    /** Whether the Flutter events carry the landmark / blendshape arrays (debug views) or only status, pose and stats. */
    @Volatile var fullDetail = true
    private var tracker: FaceTracker? = null
    private var provider: ProcessCameraProvider? = null
    private var preview: Preview? = null
    private var analysis: ImageAnalysis? = null
    private var previewView: PreviewView? = null
    var facingFront = true
        private set

    private val pipeline = TrackingPipeline(config)

    // ---- per-frame bookkeeping (analysis thread writes, result thread reads)
    private class Meta(val arrivalNs: Long, val info: FrameInfo)

    private val inFlight = ConcurrentHashMap<Long, Meta>()
    private val busy = AtomicInteger(0)
    private var lastSubmitNs = 0L
    private var lastTimestampMs = 0L
    private val bitmaps = arrayOfNulls<Bitmap>(3)
    private var bitmapIndex = 0

    /** Upright copies handed to MediaPipe (see [UprightFrame]); recycled, like [bitmaps]. */
    private val uprightBitmaps = arrayOfNulls<Bitmap>(3)
    private var uprightIndex = 0
    private val dropped = AtomicLong(0)

    // ---- stats
    private var camWindowStart = SystemClock.elapsedRealtime()
    private var camCount = 0
    private var cameraFps = 0.0
    private var trkWindowStart = SystemClock.elapsedRealtime()
    private var trkCount = 0
    private var trackerFps = 0.0
    private var inferenceMs = 0.0

    private val pendingEvent = AtomicReference<Map<String, Any?>?>(null)

    // ------------------------------------------------------------------ lifecycle

    /** Loads the model, binds the camera and starts analysis. [done] gets null on success or an error code. Main thread. */
    fun start(front: Boolean, done: (errorCode: String?) -> Unit) {
        stopInternal()
        facingFront = front
        val gen = ++generation
        running = true
        // Model creation is slow (it reads and initialises the graph), so it never runs on the main thread.
        loader.execute {
            val created = try {
                FaceTracker(activity, modelAssetPath, config, ::onTrackerResult) { code -> main.post { fatal("tracker_$code", gen) } }
            } catch (e: Throwable) {
                Log.e(TAG, "tracker creation failed: ${e.javaClass.simpleName}: ${e.message?.take(300)}", e)
                main.post { if (gen == generation) { running = false; done("model_failed") } }
                return@execute
            }
            main.post {
                if (gen != generation || !running) {
                    created.close()
                    return@post
                }
                tracker = created
                bindCamera(front, gen, done)
            }
        }
    }

    private fun bindCamera(front: Boolean, gen: Int, done: (String?) -> Unit) {
        val lifecycleOwner = activity as? LifecycleOwner
        if (lifecycleOwner == null) {
            running = false
            done("no_lifecycle_owner")
            return
        }
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            if (gen != generation || !running) return@addListener
            try {
                val cameraProvider = future.get()
                provider = cameraProvider
                val selector = if (front) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                if (!cameraProvider.hasCamera(selector)) {
                    running = false
                    done("no_camera")
                    return@addListener
                }
                // 4:3 for both use cases so the preview crop and the analysed image agree.
                val previewUseCase = Preview.Builder()
                    .setResolutionSelector(ResolutionSelector.Builder().setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY).build())
                    .build()
                val shortSide = (config.analysisLongSide * 3) / 4
                val analysisUseCase = ImageAnalysis.Builder()
                    .setResolutionSelector(
                        ResolutionSelector.Builder()
                            .setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
                            .setResolutionStrategy(ResolutionStrategy(Size(config.analysisLongSide, shortSide), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER))
                            .build(),
                    )
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                    .build()
                analysisUseCase.setAnalyzer(analysisExecutor) { proxy -> analyze(proxy, gen) }
                cameraProvider.unbindAll()
                cameraProvider.bindToLifecycle(lifecycleOwner, selector, previewUseCase, analysisUseCase)
                preview = previewUseCase
                analysis = analysisUseCase
                previewView?.let { previewUseCase.surfaceProvider = it.surfaceProvider }
                emit(TrackingEvents.ready(tracker?.activeDelegate ?: "cpu", config.delegate, tracker?.fellBack ?: false))
                done(null)
            } catch (e: Throwable) {
                Log.e(TAG, "camera bind failed: ${e.javaClass.simpleName}")
                running = false
                done("camera_failed")
            }
        }, ContextCompat.getMainExecutor(activity))
    }

    fun attachPreview(view: PreviewView) {
        previewView = view
        preview?.surfaceProvider = view.surfaceProvider
    }

    fun detachPreview(view: PreviewView) {
        if (previewView === view) {
            previewView = null
            try { preview?.surfaceProvider = null } catch (_: Throwable) {}
        }
    }

    /** Stops the camera, the tracker and every thread. Safe to call repeatedly. */
    fun stop() = stopInternal()

    private fun stopInternal() {
        generation++
        running = false
        try {
            analysis?.clearAnalyzer()
            provider?.unbindAll()
        } catch (e: Throwable) {
            Log.w(TAG, "unbind failed: ${e.javaClass.simpleName}")
        }
        analysis = null
        preview = null
        provider = null
        tracker?.close()
        tracker = null
        inFlight.clear()
        busy.set(0)
        pipeline.reset()
        pendingEvent.set(null)
        for (i in bitmaps.indices) bitmaps[i] = null
        for (i in uprightBitmaps.indices) uprightBitmaps[i] = null
    }

    fun shutdown() {
        stop()
        loader.shutdownNow()
        analysisExecutor.shutdownNow()
    }

    private fun fatal(code: String, gen: Int) {
        if (gen != generation) return
        emit(TrackingEvents.error(code, fatal = true))
    }

    // ------------------------------------------------------------------ frames

    private fun analyze(proxy: ImageProxy, gen: Int) {
        val arrival = SystemClock.elapsedRealtimeNanos()
        try {
            if (gen != generation || !running) return
            countCameraFrame()
            // Skip the frame when the tracker is still on the previous one; a stuck counter heals after one second.
            if (busy.get() >= 1 && arrival - lastSubmitNs < STUCK_NS) {
                dropped.incrementAndGet()
                return
            }
            val lm = tracker ?: return
            val rotation = proxy.imageInfo.rotationDegrees
            val bitmap = toBitmap(proxy) ?: return
            var ts = proxy.imageInfo.timestamp / 1_000_000L
            if (ts <= lastTimestampMs) ts = lastTimestampMs + 1 // MediaPipe needs strictly increasing timestamps
            lastTimestampMs = ts
            val upright = rotation == 0 || rotation == 180
            val info = FrameInfo(
                timestampMs = ts,
                width = if (upright) proxy.width else proxy.height,
                height = if (upright) proxy.height else proxy.width,
                rotationDegrees = rotation,
                mirrored = facingFront,
                facing = if (facingFront) "front" else "back",
            )
            inFlight[ts] = Meta(arrival, info)
            if (inFlight.size > MAX_PENDING) inFlight.keys.sorted().take(inFlight.size - MAX_PENDING).forEach { inFlight.remove(it) }
            busy.set(1)
            lastSubmitNs = arrival
            // Rotated here, not by MediaPipe (see UprightFrame): the landmarks and the pose matrix then refer to the upright image.
            lm.detectAsync(toUpright(bitmap, rotation), 0, ts)
        } catch (e: Throwable) {
            busy.set(0)
            Log.w(TAG, "analyze failed: ${e.javaClass.simpleName}")
        } finally {
            proxy.close()
        }
    }

    /** Draws [src] rotated clockwise by [rotation] into a recycled bitmap (one cheap canvas blit; the source is left alone). */
    private fun toUpright(src: Bitmap, rotation: Int): Bitmap {
        if (Math.floorMod(rotation, 360) == 0) return src
        val (w, h) = UprightFrame.uprightSize(src.width, src.height, rotation)
        var dst = uprightBitmaps[uprightIndex]
        if (dst == null || dst.width != w || dst.height != h) {
            dst = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            uprightBitmaps[uprightIndex] = dst
        }
        uprightIndex = (uprightIndex + 1) % uprightBitmaps.size
        val matrix = Matrix().apply { setValues(UprightFrame.matrixValues(src.width, src.height, rotation)) }
        Canvas(dst!!).drawBitmap(src, matrix, null)
        return dst
    }

    /** One copy from the camera buffer into a recycled bitmap; falls back to CameraX's converter when rows are padded. */
    private fun toBitmap(proxy: ImageProxy): Bitmap? {
        val plane = proxy.planes.firstOrNull() ?: return null
        val w = proxy.width
        val h = proxy.height
        if (plane.pixelStride != 4 || plane.rowStride != w * 4) return proxy.toBitmap()
        var bmp = bitmaps[bitmapIndex]
        if (bmp == null || bmp.width != w || bmp.height != h) {
            bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            bitmaps[bitmapIndex] = bmp
        }
        bitmapIndex = (bitmapIndex + 1) % bitmaps.size
        plane.buffer.rewind()
        bmp!!.copyPixelsFromBuffer(plane.buffer)
        return bmp
    }

    /** Runs on MediaPipe's result thread. */
    private fun onTrackerResult(timestampMs: Long, face: RawFace?) {
        busy.set(0)
        val meta = inFlight.remove(timestampMs) ?: return
        val now = SystemClock.elapsedRealtimeNanos()
        val ms = (now - meta.arrivalNs) / 1_000_000.0
        inferenceMs = if (inferenceMs == 0.0) ms else inferenceMs * 0.9 + ms * 0.1
        countTrackerFrame()
        val out = pipeline.process(timestampMs / 1000.0, face)
        val stats = FrameStats(cameraFps, trackerFps, inferenceMs, dropped.get(), pipeline.invalidFrames)
        // In-process hand-off to the renderer first (no channel hop), then the Flutter event.
        ArTrackingBus.publish(
            TrackingSample(
                timestampMs = timestampMs,
                arrivalNs = meta.arrivalNs,
                resultNs = now,
                status = out.status,
                faceFound = out.faceFound,
                matrix = out.smoothedMatrix,
                landmarks = out.smoothedLandmarks,
                blendshapes = out.smoothedBlendshapes,
                frameWidth = meta.info.width,
                frameHeight = meta.info.height,
                mirrored = meta.info.mirrored,
            ),
        )
        post(TrackingEvents.frame(meta.info, out, stats, tracker?.activeDelegate ?: "cpu", fullDetail))
    }

    /** Latest-wins hand-off to the main thread: if the UI is slow, older frames are replaced, never queued. */
    private fun post(event: Map<String, Any?>) {
        val hadPending = pendingEvent.getAndSet(event) != null
        if (hadPending) return
        main.post {
            val e = pendingEvent.getAndSet(null) ?: return@post
            if (running) emit(e)
        }
    }

    private fun countCameraFrame() {
        camCount++
        val now = SystemClock.elapsedRealtime()
        if (now - camWindowStart >= 1000) {
            cameraFps = camCount * 1000.0 / (now - camWindowStart)
            camCount = 0
            camWindowStart = now
        }
    }

    private fun countTrackerFrame() {
        trkCount++
        val now = SystemClock.elapsedRealtime()
        if (now - trkWindowStart >= 1000) {
            trackerFps = trkCount * 1000.0 / (now - trkWindowStart)
            trkCount = 0
            trkWindowStart = now
        }
    }

    companion object {
        private const val TAG = "FaceTrackingSession"
        private const val STUCK_NS = 1_000_000_000L
        private const val MAX_PENDING = 8
    }
}
