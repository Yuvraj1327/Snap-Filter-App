package com.newlooks.hairbeard.customar.render

import android.os.Debug
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Choreographer
import android.view.Surface
import com.google.android.filament.Camera
import com.google.android.filament.ColorGrading
import com.google.android.filament.Engine
import com.google.android.filament.Entity
import com.google.android.filament.EntityManager
import com.google.android.filament.Filament
import com.google.android.filament.IndirectLight
import com.google.android.filament.LightManager
import com.google.android.filament.Renderer
import com.google.android.filament.Scene
import com.google.android.filament.SwapChain
import com.google.android.filament.View
import com.google.android.filament.Viewport
import com.google.android.filament.gltfio.AssetLoader
import com.google.android.filament.gltfio.FilamentAsset
import com.google.android.filament.gltfio.Gltfio
import com.google.android.filament.gltfio.ResourceLoader
import com.google.android.filament.gltfio.UbershaderProvider
import com.newlooks.hairbeard.customar.PoseMath
import com.newlooks.hairbeard.customar.TrackingSample
import com.newlooks.hairbeard.customar.TrackingStatus
import java.nio.ByteBuffer
import java.util.ArrayDeque
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** What the renderer tells its owner. Always delivered on the main thread. */
internal interface RendererListener {
    fun onReady(info: Map<String, Any?>)
    fun onStats(stats: Map<String, Any?>)
    fun onError(code: String, fatal: Boolean, detail: String?)

    /** The tracker reports that the camera image is (not) mirrored; the overlay view flips itself to match. */
    fun onMirrored(mirrored: Boolean) {}

    /** Development-only numbers (fit factors, bounding boxes, latency). Only sent while debugging is on. */
    fun onDebug(info: Map<String, Any?>) {}
}

/** Completion of one model load. Exactly one of the two is called, on the main thread. */
internal interface LoadCallback {
    fun onLoaded(info: Map<String, Any?>)
    fun onFailed(code: String, message: String?)
}

/**
 * The native 3D renderer of the custom AR engine: Google Filament drawing glTF models onto a transparent surface that is
 * stacked over the camera preview. It owns NO camera; it only draws.
 *
 * THREADING. Filament's Engine API is driven from one thread. Everything Filament lives on [thread] (a dedicated HandlerThread
 * driven by a Choreographer); the public methods may be called from any thread and only post work or store the latest value.
 * Asset bytes are read off the main thread by the caller; the glTF parse and the texture decode run on the render thread and
 * Filament's job threads, so neither the Android main thread nor Flutter's UI thread waits for a model. Fast-changing inputs
 * (tracking samples, the debug transform) sit in atomic slots and are applied once per frame, so a 30 Hz producer can never
 * flood the render thread's queue.
 *
 * SLOTS (phase 4). Models live in named slots. The slot [MAIN_SLOT] is the phase-3 debug path: model matrix =
 * headPose * adjust * pivot. Fitted slots (`hair`, `beard`) carry a [FitProfile]; their matrices come from the tracker's
 * samples through [FaceFit], and they are hidden whenever the face is lost. Several slots can be on screen at once.
 *
 * LOADS are serialised (one gltfio ResourceLoader job at a time); a newer request for the same slot replaces an older one.
 */
internal class FilamentRenderer(private val listener: RendererListener) {
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("customar-filament").apply { start() }
    private val handler = Handler(thread.looper)

    // ---- state shared with other threads ----
    @Volatile private var disposed = false

    /** Latest-wins load tokens, one counter per slot. Created on the calling thread, so it is a concurrent map. */
    private val tokens = java.util.concurrent.ConcurrentHashMap<String, LoadTracker>()
    private val adjustSlot = AtomicReference<FloatArray?>(null)
    private val poseSlot = AtomicReference<PoseUpdate?>(null)
    private val sampleSlot = AtomicReference<TrackingSample?>(null)
    @Volatile private var debugEnabled = false

    /** A pose update: [matrix] null clears the head pose. */
    private class PoseUpdate(val matrix: FloatArray?, val confidence: Float?, val timestampMs: Long)

    // ---- render-thread state (never touched from another thread) ----
    private var engine: Engine? = null
    private var renderer: Renderer? = null
    private var scene: Scene? = null
    private var view: View? = null
    private var camera: Camera? = null
    @Entity private var cameraEntity = 0
    @Entity private var sunEntity = 0
    private var indirectLight: IndirectLight? = null
    private var colorGrading: ColorGrading? = null
    private var swapChain: SwapChain? = null
    private var materialProvider: UbershaderProvider? = null
    private var assetLoader: AssetLoader? = null
    private var resourceLoader: ResourceLoader? = null
    private var choreographer: Choreographer? = null
    private var frameCallback: Choreographer.FrameCallback? = null
    private var looping = false
    private var paused = false

    private var surfaceWidth = 0
    private var surfaceHeight = 0
    private var imageWidth = 0
    private var imageHeight = 0
    private var fovY = DEFAULT_FOV_Y
    private var cameraFovY = DEFAULT_FOV_Y
    private var lightScale = 1f
    private var adjust = RenderMath.identity()
    private var pose: FloatArray? = null
    private var poseUpdates = 0L
    private var lastPoseTimestampMs = 0L
    private var lastPoseConfidence: Float? = null
    private var recenter = false
    private var announcedReady = false
    private var reportedMirrored: Boolean? = null

    private val slots = LinkedHashMap<String, Slot>()
    private val loadQueue = ArrayDeque<PendingLoad>()
    private var active: PendingLoad? = null
    private val stats = RenderStats()
    private var droppedByRenderer = 0L

    // One face, one set of measurements: every layer (hair, beard, moustache) is fitted from the SAME smoothed measurement, so they
    // can never disagree about the size of the face (a layer loaded later used to start measuring from scratch).
    private val faceAdapter = ShapeAdapter()

    // Latency compensation (see PosePredictor): the pose is extrapolated to the moment of drawing.
    private val predictor = PosePredictor()
    @Volatile private var predictionEnabled = true
    @Volatile private var previewLatencyMs = DEFAULT_PREVIEW_LATENCY_MS
    @Volatile private var maxPredictionMs = DEFAULT_MAX_PREDICTION_MS
    private var trackedMatrix: FloatArray? = null
    private var trackedArrivalNs = 0L
    private var trackedStatus = TrackingStatus.SEARCHING
    private var predictedMs = 0.0
    private var trackedBlend: Map<String, Float>? = null

    // Rendering effort: anti-aliasing steps down on a device that cannot keep up; nothing is drawn while there is nothing to show.
    private val governor = QualityGovernor()
    private var needsClear = true
    /** Empty frames still to draw after the last model went away: one is not always enough to wipe a double/triple-buffered surface. */
    private var settleFrames = 0

    // tracking bookkeeping
    private var lastSample: TrackingSample? = null
    private var lastSampleTimestampMs = 0L
    private var samplesApplied = 0L
    private var latencyMs = 0.0
    private var lastDebugNs = 0L

    private class ModelSlot(val id: String, val asset: FilamentAsset, val center: FloatArray, val half: FloatArray) {
        var inScene = false
    }

    private class Slot(val name: String) {
        val tracker = LoadTracker()
        var model: ModelSlot? = null
        var occluders: List<ModelSlot> = emptyList()

        /** The model (and its occluders) this one replaces: kept on screen until the new model's own occluders are ready. */
        var retiring: List<ModelSlot> = emptyList()

        /** Occluders of [model] that are still loading: until they are in, the model is not shown (it would not be hidden behind the head). */
        var awaitingOccluders = 0
        var occluderDeadlineNs = 0L
        var profile: FitProfile? = null
        var userVisible = true
        var faceVisible = false
        var factors = ShapeFactors.IDENTITY
        var matrix: FloatArray? = null
        var jawWeight = 0f
        var jawTargetIndex = -1
        var recenterPivot = false
    }

    private class PendingLoad(
        val slot: Slot,
        val token: Long,
        val id: String,
        /** What to load: the model bytes, or the generated occluder. */
        var buffer: ByteBuffer?,
        val callback: LoadCallback?,
        val startedNs: Long,
        val readMs: Double,
        val profile: FitProfile?,
        val recenter: Boolean,
        /** Non-null for an occluder: the model it belongs to. */
        val occluderFor: ModelSlot? = null,
        val occluderSpec: Ellipsoid? = null,
    ) {
        var asset: FilamentAsset? = null
        var parseMs = 0.0
        var parseStartedNs = 0L
    }

    init {
        handler.post { initEngine() }
    }

    // ============================ public API (any thread) ============================

    fun attachSurface(surface: Surface, swapChainFlags: Long, width: Int, height: Int) {
        post {
            val e = engine ?: return@post
            destroySwapChain()
            swapChain = e.createSwapChain(surface, swapChainFlags)
            needsClear = true
            governor.reset()
            applyAntiAliasing(governor.samples)
            resizeInternal(width, height)
            announceReady()
        }
    }

    /** Blocks (briefly) until the SwapChain is gone: Android requires the Surface to stay valid until it is destroyed. */
    fun detachSurface() {
        if (disposed) return
        val latch = CountDownLatch(1)
        val queued = handler.post {
            try {
                destroySwapChain()
            } finally {
                latch.countDown()
            }
        }
        if (queued && !latch.await(BLOCK_TIMEOUT_MS, TimeUnit.MILLISECONDS)) Log.w(TAG, "detachSurface timed out")
    }

    fun resize(width: Int, height: Int) = post { resizeInternal(width, height) }

    /** Pause/resume drawing (app background, route hidden). Resources stay allocated. */
    fun setActive(active: Boolean) = post {
        paused = !active
        if (active) startLoop() else stopLoop()
    }

    fun configure(
        fovYDegrees: Double?,
        lightIntensity: Float?,
        predictionEnabled: Boolean? = null,
        previewLatencyMs: Double? = null,
        maxPredictionMs: Double? = null,
    ) = post {
        if (fovYDegrees != null && fovYDegrees in 10.0..120.0) fovY = fovYDegrees
        if (lightIntensity != null && lightIntensity in 0f..10f) lightScale = lightIntensity
        if (predictionEnabled != null) this.predictionEnabled = predictionEnabled
        if (previewLatencyMs != null && previewLatencyMs in 0.0..300.0) this.previewLatencyMs = previewLatencyMs
        if (maxPredictionMs != null && maxPredictionMs in 0.0..200.0) this.maxPredictionMs = maxPredictionMs
        applyCamera()
        applyLights()
    }

    /** Turns the development numbers (bounding boxes, fit factors, latency) on or off. */
    fun setDebug(enabled: Boolean) {
        debugEnabled = enabled
    }

    /**
     * Starts loading [buffer] (a GLB) into [slotName]. [profile] null = the phase-3 debug slot behaviour. Parsing, texture decoding
     * and the GPU upload happen on the render side; [callback] is called on the main thread. A newer load of the same slot makes
     * this one fail with `superseded`.
     */
    fun loadModel(slotName: String, id: String, buffer: ByteBuffer, readMs: Double, recenterPivot: Boolean, profile: FitProfile?, startedNs: Long, callback: LoadCallback) {
        // The token must be taken on the calling thread, in call order, so a later call always wins.
        val tokenHolder = tokens.getOrPut(slotName) { LoadTracker() }
        val token = tokenHolder.next()
        post {
            val e = engine
            if (e == null || assetLoader == null || resourceLoader == null) {
                fail(callback, "renderer_not_ready", null)
                return@post
            }
            val slot = slots.getOrPut(slotName) { Slot(slotName) }
            if (!tokenHolder.isCurrent(token)) {
                fail(callback, "superseded", null)
                return@post
            }
            // Drop anything older for this slot: queued loads fail, a running one is cancelled.
            val it = loadQueue.iterator()
            while (it.hasNext()) {
                val q = it.next()
                if (q.slot === slot) {
                    it.remove()
                    q.callback?.let { cb -> fail(cb, "superseded", null) }
                }
            }
            if (active?.slot === slot) cancelActive("superseded")
            loadQueue.add(PendingLoad(slot, token, id, buffer, callback, startedNs, readMs, profile, recenterPivot))
            startNextLoad()
            startLoop()
        }
    }

    /** Removes the model (and its occluders) of [slotName], or of every slot when null. */
    fun unloadModel(slotName: String?) {
        if (slotName == null) tokens.values.forEach { it.cancelAll() } else tokens[slotName]?.cancelAll()
        post {
            val names = if (slotName == null) slots.keys.toList() else listOf(slotName)
            for (n in names) {
                val slot = slots[n] ?: continue
                val it = loadQueue.iterator()
                while (it.hasNext()) {
                    val q = it.next()
                    if (q.slot === slot) {
                        it.remove()
                        q.callback?.let { cb -> fail(cb, "superseded", null) }
                    }
                }
                if (active?.slot === slot) cancelActive("superseded")
                unloadSlot(slot)
                slots.remove(n)
            }
        }
    }

    fun setModelVisible(slotName: String, visible: Boolean) = post {
        val slot = slots[slotName] ?: return@post
        slot.userVisible = visible
        applyVisibility(slot)
    }

    /** Pivot about the model's bounding-box centre instead of its own origin (neutral preview, main slot only). */
    fun setRecenter(value: Boolean) = post {
        recenter = value
        slots[MAIN_SLOT]?.let { applyMainMatrix(it) }
    }

    /** The user/debug transform (metres, model-relative). [matrix] must already be validated. */
    fun setAdjust(matrix: FloatArray) {
        adjustSlot.set(matrix)
    }

    /** The head pose in METRES (already converted from MediaPipe's centimetres), or null to clear it. Main slot only. */
    fun setHeadPose(matrixMetres: FloatArray?, confidence: Float?, timestampMs: Long) {
        poseSlot.set(PoseUpdate(matrixMetres, confidence, timestampMs))
    }

    /** The tracker's latest result (in-process, from [com.newlooks.hairbeard.customar.ArTrackingBus]); drives the fitted slots. */
    fun submitSample(sample: TrackingSample) {
        sampleSlot.set(sample)
    }

    /** Releases every GPU resource and stops the render thread. Blocks briefly so the GL context is gone when it returns. */
    fun dispose() {
        if (disposed) return
        disposed = true
        tokens.values.forEach { it.cancelAll() }
        val latch = CountDownLatch(1)
        val queued = handler.post {
            try {
                teardown()
            } catch (t: Throwable) {
                Log.e(TAG, "teardown failed: ${t.javaClass.simpleName}: ${t.message}")
            } finally {
                latch.countDown()
            }
        }
        if (queued && !latch.await(BLOCK_TIMEOUT_MS * 2, TimeUnit.MILLISECONDS)) Log.w(TAG, "dispose timed out")
        thread.quitSafely()
    }

    // ============================ render thread ============================

    private fun post(block: () -> Unit) {
        if (disposed) return
        handler.post {
            if (disposed) return@post
            try {
                block()
            } catch (t: Throwable) {
                Log.e(TAG, "render task failed: ${t.javaClass.simpleName}: ${t.message}", t)
                notifyError("renderer_error", false, "${t.javaClass.simpleName}: ${t.message?.take(200)}")
            }
        }
    }

    private fun initEngine() {
        try {
            Filament.init()
            Gltfio.init()
            val e = Engine.create()
            engine = e
            renderer = e.createRenderer().also {
                // Transparent over the camera: clear to fully transparent black every frame.
                it.clearOptions = Renderer.ClearOptions().apply {
                    clear = true
                    clearColor = doubleArrayOf(0.0, 0.0, 0.0, 0.0)
                }
            }
            scene = e.createScene()
            cameraEntity = EntityManager.get().create()
            camera = e.createCamera(cameraEntity).also {
                // A fixed, neutral exposure; the lights below are sized for it.
                it.setExposure(16f, 1f / 125f, 100f)
            }
            view = e.createView().also {
                it.scene = scene
                it.camera = camera
                it.blendMode = View.BlendMode.TRANSLUCENT
                it.antiAliasing = View.AntiAliasing.FXAA
                it.multiSampleAntiAliasingOptions = View.MultiSampleAntiAliasingOptions().apply {
                    enabled = governor.samples > 0
                    sampleCount = if (governor.samples > 0) governor.samples else 1
                }
                it.dithering = View.Dithering.NONE
                // The camera image is already tone-mapped by the device's ISP; keep the model's colours linear so it does
                // not look filmic against it.
                colorGrading = ColorGrading.Builder().toneMapping(ColorGrading.ToneMapping.LINEAR).build(e)
                it.colorGrading = colorGrading
            }
            // One neutral studio: a key light plus a soft spherical-harmonics ambient term (no environment texture needed).
            sunEntity = EntityManager.get().create()
            LightManager.Builder(LightManager.Type.DIRECTIONAL)
                .color(1f, 1f, 1f)
                .intensity(SUN_LUX)
                .direction(0.35f, -0.6f, -0.7f)
                .castShadows(false)
                .build(e, sunEntity)
            scene!!.addEntity(sunEntity)
            indirectLight = IndirectLight.Builder()
                .irradiance(3, AMBIENT_SH)
                .intensity(IBL_LUX)
                .build(e)
            scene!!.indirectLight = indirectLight
            materialProvider = UbershaderProvider(e)
            assetLoader = AssetLoader(e, materialProvider!!, EntityManager.get())
            resourceLoader = ResourceLoader(e)
            applyCamera()
            applyLights()
            startLoop()
        } catch (t: Throwable) {
            Log.e(TAG, "Filament init failed: ${t.javaClass.simpleName}: ${t.message}", t)
            notifyError("renderer_init_failed", true, "${t.javaClass.simpleName}: ${t.message?.take(200)}")
            try {
                teardown()
            } catch (_: Throwable) {
            }
        }
    }

    private fun announceReady() {
        val e = engine ?: return
        val info = mapOf(
            "backend" to e.backend.name,
            "featureLevel" to e.activeFeatureLevel.name,
            "width" to surfaceWidth,
            "height" to surfaceHeight,
            "announcedBefore" to announcedReady,
        )
        announcedReady = true
        main.post { if (!disposed) listener.onReady(info) }
    }

    private fun resizeInternal(width: Int, height: Int) {
        if (width <= 0 || height <= 0) return
        surfaceWidth = width
        surfaceHeight = height
        view?.viewport = Viewport(0, 0, width, height)
        needsClear = true
        applyCamera()
    }

    /**
     * The projection. Without tracker samples it is the plain 63 degree camera of phase 3. With samples it shows exactly the part
     * of the analysed image that the cover-fitted preview shows ([FaceFit.visibleVfovDeg]), so a pose that MediaPipe computed
     * for the whole image lands on the same pixels as the face in the preview.
     */
    private fun applyCamera() {
        val cam = camera ?: return
        val aspect = if (surfaceHeight > 0) surfaceWidth.toDouble() / surfaceHeight else 1.0
        cameraFovY = if (imageWidth > 0 && imageHeight > 0) FaceFit.visibleVfovDeg(imageWidth, imageHeight, surfaceWidth, surfaceHeight, fovY) else fovY
        cam.setProjection(cameraFovY, aspect, NEAR_M, FAR_M, Camera.Fov.VERTICAL)
    }

    private fun applyLights() {
        val e = engine ?: return
        val lm = e.lightManager
        val inst = lm.getInstance(sunEntity)
        if (inst != 0) lm.setIntensity(inst, SUN_LUX * lightScale)
        indirectLight?.intensity = IBL_LUX * lightScale
    }

    private fun startLoop() {
        if (looping || paused || disposed || engine == null) return
        val c = choreographer ?: Choreographer.getInstance().also { choreographer = it }
        val cb = frameCallback ?: Choreographer.FrameCallback { ns -> doFrame(ns) }.also { frameCallback = it }
        looping = true
        c.postFrameCallback(cb)
    }

    private fun stopLoop() {
        looping = false
        frameCallback?.let { choreographer?.removeFrameCallback(it) }
        stats.reset()
    }

    private fun doFrame(frameTimeNanos: Long) {
        if (!looping || disposed) return
        choreographer?.postFrameCallback(frameCallback!!)
        val t0 = System.nanoTime()
        var rendered = false
        try {
            pumpLoad()
            applyPendingInputs()
            val sc = swapChain
            val r = renderer
            val v = view
            // Nothing on screen and nothing to clear: the GPU rests (the last drawn frame, empty, stays on the surface).
            val content = hasVisibleContent()
            if (sc != null && r != null && v != null && surfaceWidth > 0 && (content || settleFrames > 0 || needsClear)) {
                if (r.beginFrame(sc, frameTimeNanos)) {
                    r.render(v)
                    r.endFrame()
                    rendered = true
                    needsClear = false
                    settleFrames = if (content) SETTLE_FRAMES else settleFrames - 1
                } else {
                    droppedByRenderer++
                }
            }
        } catch (t: Throwable) {
            Log.e(TAG, "frame failed: ${t.javaClass.simpleName}: ${t.message}", t)
            notifyError("renderer_error", false, "${t.javaClass.simpleName}: ${t.message?.take(200)}")
        }
        val now = System.nanoTime()
        val snap = stats.frame(now, (now - t0) / 1e6, rendered)
        if (snap != null && swapChain != null) {
            governor.onWindow(snap.avgFrameMs, snap.frames)?.let { applyAntiAliasing(it) }
            emitStats(snap)
        }
        if (debugEnabled && now - lastDebugNs > DEBUG_INTERVAL_NS) {
            lastDebugNs = now
            emitDebug()
        }
    }

    private fun applyPendingInputs() {
        var mainChanged = false
        adjustSlot.getAndSet(null)?.let {
            adjust = it
            mainChanged = true
        }
        poseSlot.getAndSet(null)?.let {
            pose = it.matrix
            lastPoseConfidence = it.confidence
            lastPoseTimestampMs = it.timestampMs
            poseUpdates++
            mainChanged = true
        }
        if (mainChanged) slots[MAIN_SLOT]?.let { applyMainMatrix(it) }
        sampleSlot.getAndSet(null)?.let { applySample(it) }
        // Every drawn frame, not only when a sample arrives: the pose is carried forward to the moment of drawing.
        updateSlotTransforms(SystemClock.elapsedRealtimeNanos())
        releaseLateOccluders()
    }

    // ---------------------------------------------------------------- fitting

    private fun applySample(s: TrackingSample) {
        lastSample = s
        if (s.frameWidth != imageWidth || s.frameHeight != imageHeight) {
            imageWidth = s.frameWidth
            imageHeight = s.frameHeight
            applyCamera()
        }
        if (reportedMirrored != s.mirrored) {
            reportedMirrored = s.mirrored
            val mirrored = s.mirrored
            main.post { if (!disposed) listener.onMirrored(mirrored) }
        }
        val dtMs = if (lastSampleTimestampMs == 0L) 33f else (s.timestampMs - lastSampleTimestampMs).toFloat()
        lastSampleTimestampMs = s.timestampMs
        val matrix = s.matrix?.let { RenderMath.validated(it) }
        val tracking = (s.status == TrackingStatus.TRACKING || s.status == TrackingStatus.HELD) && matrix != null
        var posePitch = 0f
        var poseYaw = 0f
        if (tracking && matrix != null) {
            val p = PoseMath.poseOf(matrix)
            poseYaw = p.yaw.toFloat()
            posePitch = p.pitch.toFloat()
        }
        val aspect = if (s.frameHeight > 0) s.frameWidth.toFloat() / s.frameHeight else 0.75f
        if (!tracking || matrix == null) {
            trackedMatrix = null
            predictor.reset()
            // A face that stays away is probably a different person next time: measure again.
            if (s.status == TrackingStatus.LOST || s.status == TrackingStatus.SEARCHING) faceAdapter.reset()
        } else {
            if (s.status == TrackingStatus.TRACKING) {
                if (s.landmarks != null) faceAdapter.update(FaceFit.measure(s.landmarks, matrix, aspect), poseYaw, posePitch, dtMs)
                // Only a real new measurement teaches the predictor a velocity (a held, repeated pose would read as "stopped").
                predictor.update(s.arrivalNs / 1e9, matrix)
                trackedBlend = s.blendshapes
            }
            trackedMatrix = matrix
            trackedArrivalNs = s.arrivalNs
            trackedStatus = s.status
        }
        val measure = faceAdapter.current()
        for (slot in slots.values) {
            val profile = slot.profile ?: continue
            val model = slot.model ?: continue
            if (!tracking || matrix == null) {
                if (slot.faceVisible) {
                    slot.faceVisible = false
                    applyVisibility(slot)
                }
                continue
            }
            slot.factors = FaceFit.factors(profile, measure)
            if (profile.jawMorph != null && slot.jawTargetIndex >= 0) {
                slot.jawWeight = FaceFit.jawWeight(s.blendshapes?.get("jawOpen") ?: trackedBlend?.get("jawOpen"), profile.jawGain)
                applyMorph(slot, model)
            }
            if (!slot.faceVisible) {
                slot.faceVisible = true
                applyVisibility(slot)
            }
        }
        updateSlotTransforms(SystemClock.elapsedRealtimeNanos())
        samplesApplied++
        val applied = (SystemClock.elapsedRealtimeNanos() - s.arrivalNs) / 1e6
        latencyMs = if (latencyMs == 0.0) applied else latencyMs * 0.9 + applied * 0.1
    }

    /**
     * Places every fitted layer for the moment [nowNs] is drawn. The face pose of the last analysed frame is old by the time it is on
     * screen (analysis + waiting for the next draw), while the preview shows newer frames, so the pose is advanced by that age minus
     * the preview's own latency ([PosePredictor]). Nothing is predicted while the face is only "held" (not seen), or when turned off.
     */
    private fun updateSlotTransforms(nowNs: Long) {
        val base = trackedMatrix ?: return
        var pose = base
        predictedMs = 0.0
        if (predictionEnabled && trackedStatus == TrackingStatus.TRACKING) {
            val ageMs = (nowNs - trackedArrivalNs) / 1e6
            val horizonMs = (ageMs - previewLatencyMs).coerceIn(0.0, maxPredictionMs)
            if (horizonMs > 0.0) {
                pose = predictor.predict(horizonMs / 1e3, base)
                predictedMs = if (pose === base) 0.0 else horizonMs
            }
        }
        for (slot in slots.values) {
            val profile = slot.profile ?: continue
            if (slot.model == null || !slot.faceVisible) continue
            val m = FaceFit.modelMatrixMetres(pose, profile, slot.factors)
            slot.matrix = m
            setSlotTransform(slot, m)
        }
    }

    private fun setSlotTransform(slot: Slot, m: FloatArray) {
        val e = engine ?: return
        val tm = e.transformManager
        slot.model?.let {
            val inst = tm.getInstance(it.asset.root)
            if (inst != 0) tm.setTransform(inst, m)
        }
        for (o in slot.occluders) {
            val inst = tm.getInstance(o.asset.root)
            if (inst != 0) tm.setTransform(inst, m)
        }
        // The model being replaced stays on screen for a moment and must keep following the face.
        for (old in slot.retiring) {
            val inst = tm.getInstance(old.asset.root)
            if (inst != 0) tm.setTransform(inst, m)
        }
    }

    private fun applyMorph(slot: Slot, model: ModelSlot) {
        val e = engine ?: return
        val rm = e.renderableManager
        for (entity in model.asset.renderableEntities) {
            val inst = rm.getInstance(entity)
            if (inst == 0) continue
            val count = rm.getMorphTargetCount(inst)
            if (count <= slot.jawTargetIndex) continue
            val weights = FloatArray(count)
            weights[slot.jawTargetIndex] = slot.jawWeight
            rm.setMorphWeights(inst, weights, 0)
        }
    }

    /** Phase-3 debug matrix: head pose (if any) x adjust x optional pivot. */
    private fun applyMainMatrix(slot: Slot) {
        val m = slot.model ?: return
        var matrix = adjust
        pose?.let { matrix = RenderMath.multiply(it, matrix) }
        if (recenter) matrix = RenderMath.multiply(matrix, RenderMath.translation(-m.center[0], -m.center[1], -m.center[2]))
        slot.matrix = matrix
        setSlotTransform(slot, matrix)
    }

    /**
     * A fitted model is shown only once its occluders are in: without them the part of a hairstyle behind the head would be drawn over
     * the face for the frames between "model ready" and "occluder ready".
     */
    private fun shouldShow(slot: Slot): Boolean =
        slot.userVisible && (slot.profile == null || (slot.faceVisible && slot.awaitingOccluders == 0))

    private fun applyVisibility(slot: Slot) {
        val s = scene ?: return
        val show = shouldShow(slot)
        // The model being replaced is on screen exactly while the new one is not (and the face is there): no empty frame in between.
        val showOld = slot.userVisible && (slot.profile == null || slot.faceVisible) && !show
        fun apply(models: List<ModelSlot>, on: Boolean) {
            for (m in models) {
                if (on && !m.inScene) {
                    s.addEntities(m.asset.entities)
                    m.inScene = true
                } else if (!on && m.inScene) {
                    s.removeEntities(m.asset.entities)
                    m.inScene = false
                }
            }
        }
        apply(listOfNotNull(slot.model) + slot.occluders, show)
        apply(slot.retiring, showOld)
    }

    private fun hasVisibleContent(): Boolean = slots.values.any { slot ->
        slot.model?.inScene == true || slot.occluders.any { it.inScene } || slot.retiring.any { it.inScene }
    }

    /** A model whose occluders never arrived (a failed load) is shown anyway after a short while: a hairstyle beats no hairstyle. */
    private fun releaseLateOccluders() {
        var now = 0L
        for (slot in slots.values) {
            if (slot.awaitingOccluders <= 0) continue
            if (now == 0L) now = System.nanoTime()
            if (now > slot.occluderDeadlineNs) {
                Log.w(TAG, "occluders of ${slot.name} did not arrive in time; showing the model without them")
                slot.awaitingOccluders = 0
                retireDone(slot)
                applyVisibility(slot)
            }
        }
    }

    /** The replacement is ready: the model it replaced goes. */
    private fun retireDone(slot: Slot) {
        if (slot.retiring.isEmpty()) return
        val s = scene
        for (old in slot.retiring) {
            if (old.inScene) s?.removeEntities(old.asset.entities)
            old.inScene = false
            destroyAsset(old.asset)
        }
        slot.retiring = emptyList()
    }

    /** One of [p]'s occluders will not come (failed or cancelled): stop waiting for it. */
    private fun occluderSettled(p: PendingLoad) {
        val owner = p.occluderFor ?: return
        val slot = p.slot
        if (slot.model !== owner || slot.awaitingOccluders <= 0) return
        slot.awaitingOccluders--
        if (slot.awaitingOccluders == 0) {
            retireDone(slot)
            applyVisibility(slot)
        }
    }

    private fun applyAntiAliasing(samples: Int) {
        val v = view ?: return
        v.multiSampleAntiAliasingOptions = View.MultiSampleAntiAliasingOptions().apply {
            enabled = samples > 0
            sampleCount = if (samples > 0) samples else 1
        }
        Log.i(TAG, "anti-aliasing: ${if (samples > 0) "${samples}x MSAA" else "FXAA only"}")
    }

    // ---------------------------------------------------------------- loading

    private fun startNextLoad() {
        if (active != null) return
        val loader = assetLoader ?: return
        val resources = resourceLoader ?: return
        while (true) {
            val next = loadQueue.poll() ?: return
            val tracker = tokens[next.slot.name]
            if (next.occluderFor == null && tracker != null && !tracker.isCurrent(next.token)) {
                next.callback?.let { fail(it, "superseded", null) }
                continue
            }
            val buffer = next.buffer ?: continue
            next.parseStartedNs = System.nanoTime()
            val asset = try {
                loader.createAsset(buffer)
            } catch (t: Throwable) {
                Log.e(TAG, "createAsset threw: ${t.javaClass.simpleName}: ${t.message}")
                null
            }
            if (asset == null) {
                next.callback?.let { fail(it, "model_invalid", "The glTF could not be parsed.") }
                occluderSettled(next)
                continue
            }
            next.asset = asset
            next.parseMs = (System.nanoTime() - next.parseStartedNs) / 1e6
            val started = try {
                resources.asyncBeginLoad(asset)
            } catch (t: Throwable) {
                Log.e(TAG, "asyncBeginLoad threw: ${t.javaClass.simpleName}: ${t.message}")
                false
            }
            if (!started) {
                destroyAsset(asset)
                next.callback?.let { fail(it, "model_load_failed", "The texture decode could not start.") }
                occluderSettled(next)
                continue
            }
            active = next
            return
        }
    }

    private fun pumpLoad() {
        val p = active ?: run {
            if (loadQueue.isNotEmpty()) startNextLoad()
            return
        }
        val loader = resourceLoader ?: return
        val tracker = tokens[p.slot.name]
        if (p.occluderFor == null && tracker != null && !tracker.isCurrent(p.token)) {
            cancelActive("superseded")
            return
        }
        loader.asyncUpdateLoad()
        if (loader.asyncGetLoadProgress() < 1f) {
            if ((System.nanoTime() - p.startedNs) / 1e6 > LOAD_TIMEOUT_MS) cancelActive("model_load_timeout")
            return
        }
        val asset = p.asset ?: return
        // Done: the textures are on the GPU and the source bytes are no longer needed.
        asset.releaseSourceData()
        p.buffer = null
        active = null
        if (p.occluderFor != null) {
            finishOccluder(p, asset)
        } else {
            finishModel(p, asset)
        }
        startNextLoad()
    }

    private fun finishModel(p: PendingLoad, asset: FilamentAsset) {
        val slot = p.slot
        // The new model replaces the old one only now, so the user never sees an empty frame while a model loads; and the old one stays
        // on screen until the new one's occluders are in (see [shouldShow]), so a switch never shows a hairstyle un-occluded either.
        retireDone(slot) // an older replacement that never finished
        val replaced = listOfNotNull(slot.model) + slot.occluders
        slot.model = null
        slot.occluders = emptyList()
        slot.retiring = replaced
        val box = asset.boundingBox
        val center = box.center
        val half = box.halfExtent
        val model = ModelSlot(p.id, asset, center, half)
        slot.model = model
        slot.profile = p.profile
        slot.recenterPivot = p.recenter
        slot.faceVisible = slot.faceVisible && p.profile != null && trackedMatrix != null
        slot.awaitingOccluders = p.profile?.occluders?.size ?: 0
        slot.occluderDeadlineNs = System.nanoTime() + OCCLUDER_WAIT_NS
        slot.factors = if (p.profile != null) FaceFit.factors(p.profile, faceAdapter.current()) else ShapeFactors.IDENTITY
        slot.jawTargetIndex = -1
        val jaw = p.profile?.jawMorph
        if (jaw != null) {
            for (entity in asset.renderableEntities) {
                val idx = asset.getMorphTargetNames(entity).indexOf(jaw)
                if (idx >= 0) {
                    slot.jawTargetIndex = idx
                    break
                }
            }
        }
        if (slot.profile == null) {
            recenter = p.recenter
            applyMainMatrix(slot)
        } else {
            // Re-apply the latest face (if any) right away; and build the depth-only occluders. They go to the FRONT of the queue: the
            // model is hidden until they are in, so they must not wait behind the models of other layers.
            lastSample?.let { applySample(it) }
            p.profile?.occluders?.asReversed()?.forEach { spec ->
                loadQueue.addFirst(
                    PendingLoad(slot, p.token, "${p.id}:occluder", OccluderGlb.build(spec), null, System.nanoTime(), 0.0, null, false, model, spec),
                )
            }
            if (slot.awaitingOccluders == 0) retireDone(slot)
        }
        applyVisibility(slot)
        val totalMs = (System.nanoTime() - p.startedNs) / 1e6
        val info = mapOf(
            "id" to p.id,
            "loadMs" to totalMs,
            "readMs" to p.readMs,
            "parseMs" to p.parseMs,
            "entities" to asset.entities.size,
            "renderables" to asset.renderableEntities.size,
            "center" to center.map { it.toDouble() },
            "halfExtent" to half.map { it.toDouble() },
            "morphTargets" to morphTargetCount(asset),
            "jawMorph" to (slot.jawTargetIndex >= 0),
        )
        main.post { p.callback?.onLoaded(info) }
    }

    private fun morphTargetCount(asset: FilamentAsset): Int {
        val rm = engine?.renderableManager ?: return 0
        var best = 0
        for (entity in asset.renderableEntities) {
            val inst = rm.getInstance(entity)
            if (inst != 0) best = maxOf(best, rm.getMorphTargetCount(inst))
        }
        return best
    }

    private fun finishOccluder(p: PendingLoad, asset: FilamentAsset) {
        val slot = p.slot
        val owner = p.occluderFor
        if (owner == null || slot.model !== owner) {
            // The model it belonged to was replaced or removed while this was loading.
            destroyAsset(asset)
            return
        }
        // Depth only: write depth, never colour. The camera image shows through; geometry behind the head is hidden.
        for (mi in asset.instance.materialInstances) {
            mi.setColorWrite(false)
            mi.setDepthWrite(true)
            mi.setDepthCulling(true)
        }
        val o = ModelSlot("occluder", asset, floatArrayOf(0f, 0f, 0f), floatArrayOf(0f, 0f, 0f))
        slot.occluders = slot.occluders + o
        slot.matrix?.let { setSlotTransform(slot, it) }
        if (slot.awaitingOccluders > 0) slot.awaitingOccluders--
        if (slot.awaitingOccluders == 0) retireDone(slot)
        applyVisibility(slot)
    }

    private fun cancelActive(code: String) {
        val p = active ?: return
        active = null
        try {
            resourceLoader?.asyncCancelLoad()
        } catch (t: Throwable) {
            Log.w(TAG, "asyncCancelLoad: ${t.message}")
        }
        p.asset?.let { destroyAsset(it) }
        p.buffer = null
        resetResourceLoader()
        p.callback?.let { fail(it, code, null) }
        occluderSettled(p)
    }

    /**
     * WORKAROUND for Filament 1.75.1: `StbProvider::cancelDecoding()` marks cancelled textures as popped WITHOUT counting them, so
     * after any cancelled load `asyncGetLoadProgress()` (popped / pushed, cumulative per provider) can never reach 1.0 again and
     * every later load on the same ResourceLoader would hang until the timeout. A fresh ResourceLoader has fresh counters.
     * (Found by the rapid model-switching test on the emulator; see docs/FILAMENT_3D_RENDERER.md.) Callers must not keep a
     * reference to the old loader across this call.
     */
    private fun resetResourceLoader() {
        val e = engine ?: return
        try {
            resourceLoader?.destroy()
        } catch (t: Throwable) {
            Log.w(TAG, "ResourceLoader.destroy: ${t.message}")
        }
        resourceLoader = ResourceLoader(e)
    }

    private fun unloadSlot(slot: Slot) {
        val s = scene
        slot.model?.let {
            if (it.inScene) s?.removeEntities(it.asset.entities)
            destroyAsset(it.asset)
        }
        for (o in slot.occluders) {
            if (o.inScene) s?.removeEntities(o.asset.entities)
            destroyAsset(o.asset)
        }
        retireDone(slot)
        slot.model = null
        slot.occluders = emptyList()
        slot.awaitingOccluders = 0
        slot.matrix = null
        slot.faceVisible = false
    }

    private fun destroyAsset(asset: FilamentAsset) {
        try {
            assetLoader?.destroyAsset(asset)
        } catch (t: Throwable) {
            Log.w(TAG, "destroyAsset: ${t.message}")
        }
    }

    private fun destroySwapChain() {
        val sc = swapChain ?: return
        swapChain = null
        // Pending GPU work referencing the surface must finish before it goes away.
        engine?.flushAndWait()
        engine?.destroySwapChain(sc)
    }

    // ---------------------------------------------------------------- reporting

    private fun emitStats(s: RenderStats.Snapshot) {
        val map = mapOf(
            "fps" to s.fps,
            "avgFrameMs" to s.avgFrameMs,
            "maxFrameMs" to s.maxFrameMs,
            "frames" to s.frames,
            "skipped" to s.skipped,
            "totalFrames" to s.totalFrames,
            "droppedByRenderer" to droppedByRenderer,
            "modelLoaded" to slots.values.any { it.model != null },
            "loading" to (active != null || loadQueue.isNotEmpty()),
            "poseUpdates" to poseUpdates,
            "lastPoseTimestampMs" to lastPoseTimestampMs,
            "nativeHeapMb" to Debug.getNativeHeapAllocatedSize() / 1048576.0,
            "width" to surfaceWidth,
            "height" to surfaceHeight,
            "trackingToRenderMs" to latencyMs,
            "samplesApplied" to samplesApplied,
            "msaaSamples" to governor.samples,
            "predictedMs" to predictedMs,
            "predictionEnabled" to predictionEnabled,
        )
        main.post { if (!disposed) listener.onStats(map) }
    }

    private fun emitDebug() {
        val aspect = if (surfaceHeight > 0) surfaceWidth.toFloat() / surfaceHeight else 1f
        val perSlot = slots.values.mapNotNull { slot ->
            val model = slot.model ?: return@mapNotNull null
            val m = slot.matrix
            var bbox: List<Double>? = null
            var yaw = 0.0
            var pitch = 0.0
            var roll = 0.0
            var pos: List<Double>? = null
            if (m != null) {
                val c = model.center
                val h = model.half
                var minX = 1f; var minY = 1f; var maxX = 0f; var maxY = 0f
                var any = false
                for (dx in intArrayOf(-1, 1)) for (dy in intArrayOf(-1, 1)) for (dz in intArrayOf(-1, 1)) {
                    val pt = FaceFit.projectToView(m, c[0] + dx * h[0], c[1] + dy * h[1], c[2] + dz * h[2], cameraFovY, aspect) ?: continue
                    any = true
                    minX = minOf(minX, pt[0]); maxX = maxOf(maxX, pt[0])
                    minY = minOf(minY, pt[1]); maxY = maxOf(maxY, pt[1])
                }
                if (any) bbox = listOf(minX.toDouble(), minY.toDouble(), maxX.toDouble(), maxY.toDouble())
                val pp = PoseMath.poseOf(m)
                yaw = pp.yaw; pitch = pp.pitch; roll = pp.roll
                pos = listOf(m[12].toDouble(), m[13].toDouble(), m[14].toDouble())
            }
            mapOf(
                "slot" to slot.name,
                "id" to model.id,
                "shown" to model.inScene,
                "bbox" to bbox,
                "position" to pos,
                "yaw" to yaw,
                "pitch" to pitch,
                "roll" to roll,
                "sx" to slot.factors.sx.toDouble(),
                "sy" to slot.factors.sy.toDouble(),
                "sz" to slot.factors.sz.toDouble(),
                "shapeSamples" to faceAdapter.samples,
                "jawWeight" to slot.jawWeight.toDouble(),
            )
        }
        val info = mapOf(
            "slots" to perSlot,
            "trackingToRenderMs" to latencyMs,
            "visibleVfov" to cameraFovY,
            "imageWidth" to imageWidth,
            "imageHeight" to imageHeight,
            "status" to (lastSample?.status?.wire ?: "none"),
            "sampleAgeMs" to (lastSample?.let { (SystemClock.elapsedRealtimeNanos() - it.resultNs) / 1e6 } ?: -1.0),
        )
        main.post { if (!disposed) listener.onDebug(info) }
    }

    private fun fail(callback: LoadCallback, code: String, message: String?) {
        main.post { callback.onFailed(code, message) }
    }

    private fun notifyError(code: String, fatal: Boolean, detail: String?) {
        main.post { if (!disposed) listener.onError(code, fatal, detail) }
    }

    /** Frees everything in the reverse order of creation. Render thread only. */
    private fun teardown() {
        stopLoop()
        cancelActive("superseded")
        loadQueue.forEach { it.callback?.let { cb -> fail(cb, "superseded", null) } }
        loadQueue.clear()
        for (slot in slots.values.toList()) unloadSlot(slot)
        slots.clear()
        val e = engine
        if (e != null) {
            destroySwapChain()
            resourceLoader?.destroy()
            assetLoader?.destroy()
            materialProvider?.destroyMaterials()
            materialProvider?.destroy()
            scene?.let { s ->
                s.indirectLight = null
                if (sunEntity != 0) s.removeEntity(sunEntity)
            }
            indirectLight?.let { e.destroyIndirectLight(it) }
            if (sunEntity != 0) {
                e.lightManager.destroy(sunEntity)
                e.destroyEntity(sunEntity)
                EntityManager.get().destroy(sunEntity)
            }
            view?.let {
                it.colorGrading = null
                e.destroyView(it)
            }
            colorGrading?.let { e.destroyColorGrading(it) }
            scene?.let { e.destroyScene(it) }
            renderer?.let { e.destroyRenderer(it) }
            if (cameraEntity != 0) {
                e.destroyCameraComponent(cameraEntity)
                e.destroyEntity(cameraEntity)
                EntityManager.get().destroy(cameraEntity)
            }
            e.flushAndWait()
            e.destroy()
        }
        engine = null
        resourceLoader = null
        assetLoader = null
        materialProvider = null
        indirectLight = null
        colorGrading = null
        scene = null
        view = null
        renderer = null
        camera = null
        sunEntity = 0
        cameraEntity = 0
    }

    companion object {
        private const val TAG = "CustomArFilament"
        private const val BLOCK_TIMEOUT_MS = 1500L
        private const val LOAD_TIMEOUT_MS = 30_000.0
        private const val DEBUG_INTERVAL_NS = 100_000_000L

        /** How long a model waits for its occluders before it is shown without them. */
        private const val OCCLUDER_WAIT_NS = 1_500_000_000L

        /** Empty frames drawn after the last model is removed, so the surface really shows nothing before drawing stops. */
        private const val SETTLE_FRAMES = 8

        /**
         * How much older than the picture the pose is for a reason that is NOT the analysis: the camera frame travels to the screen
         * for about this long, so a pose is only "late" by its age minus this. A starting value, to be tuned on physical devices.
         */
        const val DEFAULT_PREVIEW_LATENCY_MS = 45.0

        /** The most a pose is ever carried forward. */
        const val DEFAULT_MAX_PREDICTION_MS = 70.0

        /** The phase-3 debug slot: no fitting, driven by `setTransform` / `setHeadPose`. */
        const val MAIN_SLOT = "main"

        /** MediaPipe's face-pose projection is 63 degrees vertical (docs/MEDIAPIPE_FACE_TRACKING.md). */
        const val DEFAULT_FOV_Y = 63.0
        private const val NEAR_M = 0.02
        private const val FAR_M = 20.0
        private const val SUN_LUX = 60_000f
        private const val IBL_LUX = 20_000f

        /** Pre-scaled SH (3 bands, RGB): a neutral ambient with a faint top light. sh[0] is the average irradiance. */
        private val AMBIENT_SH = floatArrayOf(
            1.00f, 1.00f, 1.00f, // L00
            0.25f, 0.25f, 0.25f, // L1-1 (+Y)
            0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f,
            0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f,
            0f, 0f, 0f,
        )
    }
}
