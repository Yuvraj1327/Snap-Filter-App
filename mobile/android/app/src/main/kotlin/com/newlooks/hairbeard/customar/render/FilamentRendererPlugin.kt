package com.newlooks.hairbeard.customar.render

import android.app.ActivityManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import com.newlooks.hairbeard.customar.ArTrackingBus
import com.newlooks.hairbeard.customar.TrackingSample
import java.io.File
import java.io.FileNotFoundException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

/**
 * Flutter bridge for the Filament 3D renderer (custom AR engine, phase 3). It has NO camera code: the camera and the tracking
 * stay in `FaceTrackingPlugin` (phase 2); this plugin only draws on a transparent view that Flutter stacks above the preview.
 *
 * MethodChannel [CHANNEL] (schema 1):
 *  - `availability` -> {available, reason?, glEsVersion, filamentVersion, platform}
 *  - `loadModel` {id, asset | file, recenter} -> {id, loadMs, readMs, parseMs, entities, renderables, center, halfExtent}
 *        errors: renderer_not_ready, model_missing, model_invalid, model_too_large, model_load_failed, model_load_timeout,
 *        superseded, bad_arguments
 *  - `loadModel` also takes (phase 4) `slot` ("main" by default; "hair"/"beard" are fitted slots) and `fit` {kind, offsetCm, ...}
 *  - `unloadModel` {slot?}, `setVisible` {slot?, visible}, `setActive` {active}, `setMirrored` {mirrored}, `setRecenter` {recenter}
 *  - `setDebug` {enabled}: emits `debug` events (bounding boxes, fit factors, latency)
 *  - `captureComposite` {background?} -> {path, width, height, overlayDrawn}: the preview with the 3D overlay, as a JPEG in the cache
 *        dir. With `background` (a path from `trackStill`) it is that still photo with the overlay on top instead.
 *  - `trackStill` {path} -> {path, width, height, found, reason?}: turns a gallery photo upright, shrinks it, and looks for a face with
 *        the same MediaPipe model as the camera (IMAGE mode). Holds the result for `publishStill`. Errors: bad_arguments,
 *        unsupported_sdk, photo_unreadable, tracker_failed
 *  - `publishStill` -> bool: hands the held face to the renderer as if it came from the camera (call it after `ready`)
 *  - `setTransform` {matrix: 16 doubles, metres, column-major}          -> invalid_transform on a bad matrix
 *  - `setHeadPose` {matrix?: 16 doubles, units: "cm"|"m", confidence?, timestampMs}   (no matrix clears it)
 *  - `configure` {fovY?, lightIntensity?}
 * EventChannel [EVENTS]: {type: ready|stats|error, ...}.
 * Platform view [VIEW_TYPE]: the transparent surface. One renderer at a time; a new view replaces the old one.
 */
class FilamentRendererPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var flutterAssets: FlutterPlugin.FlutterAssets? = null
    private var appContext: Context? = null
    private var active: FilamentOverlayView? = null
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor { r -> Thread(r, "customar-model-io").apply { isDaemon = true } }

    /** The face found in the last still photo (see `trackStill`); samples published before a renderer exists are lost, so it is kept. */
    @Volatile private var stillSample: TrackingSample? = null

    /** The upright copy written for the last still photo: replaced (and deleted) by the next one, and deleted on detach. */
    @Volatile private var stillCopy: File? = null

    private val listener = object : RendererListener {
        override fun onReady(info: Map<String, Any?>) {
            sink?.success(info + mapOf("type" to "ready"))
        }

        override fun onStats(stats: Map<String, Any?>) {
            sink?.success(stats + mapOf("type" to "stats"))
        }

        override fun onError(code: String, fatal: Boolean, detail: String?) {
            sink?.success(mapOf("type" to "error", "code" to code, "fatal" to fatal, "detail" to detail))
        }

        override fun onMirrored(mirrored: Boolean) {
            active?.setMirrored(mirrored)
        }

        override fun onDebug(info: Map<String, Any?>) {
            sink?.success(info + mapOf("type" to "debug"))
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        flutterAssets = binding.flutterAssets
        appContext = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
        events = EventChannel(binding.binaryMessenger, EVENTS).also { it.setStreamHandler(this) }
        // Phase 4: the tracker's results arrive in-process (no channel hop, no pixels), straight into the renderer.
        ArTrackingBus.listener = { sample -> active?.renderer?.submitSample(sample) }
        binding.platformViewRegistry.registerViewFactory(VIEW_TYPE, object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                // A newer view replaces an older one: only one GL context at a time.
                active?.dispose()
                val renderer = FilamentRenderer(listener)
                val view = FilamentOverlayView(context, renderer) { disposed -> if (active === disposed) active = null }
                active = view
                return view
            }
        })
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        ArTrackingBus.listener = null
        stillCopy?.delete()
        stillCopy = null
        stillSample = null
        active?.dispose()
        active = null
        methods?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        methods = null
        events = null
        sink = null
        flutterAssets = null
        appContext = null
        io.shutdownNow()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "availability" -> result.success(availability())
            "loadModel" -> loadModel(call, result)
            "captureComposite" -> captureComposite(call.argument<String>("background"), result)
            "trackStill" -> trackStill(call.argument<String>("path"), result)
            "publishStill" -> {
                val sample = stillSample
                val view = active
                if (sample == null || view == null) {
                    result.success(false)
                } else {
                    view.renderer.submitSample(sample)
                    result.success(true)
                }
            }
            else -> {
                val view = active
                if (view == null) {
                    result.error("renderer_not_ready", "There is no 3D surface yet.", null)
                    return
                }
                handleOnView(view, call, result)
            }
        }
    }

    private fun handleOnView(view: FilamentOverlayView, call: MethodCall, result: MethodChannel.Result) {
        val r = view.renderer
        when (call.method) {
            "unloadModel" -> {
                r.unloadModel(call.argument<String>("slot"))
                result.success(null)
            }
            "setVisible" -> {
                r.setModelVisible(call.argument<String>("slot") ?: FilamentRenderer.MAIN_SLOT, call.argument<Boolean>("visible") ?: true)
                result.success(null)
            }
            "setDebug" -> {
                r.setDebug(call.argument<Boolean>("enabled") ?: false)
                result.success(null)
            }
            "setRecenter" -> {
                r.setRecenter(call.argument<Boolean>("recenter") ?: false)
                result.success(null)
            }
            "setActive" -> {
                r.setActive(call.argument<Boolean>("active") ?: true)
                result.success(null)
            }
            "setMirrored" -> {
                view.setMirrored(call.argument<Boolean>("mirrored") ?: false)
                result.success(null)
            }
            "setTransform" -> {
                val m = RenderMath.validated(toFloatArray(call.argument<Any>("matrix")))
                if (m == null) {
                    result.error("invalid_transform", "The matrix is not a finite 4x4 transform.", null)
                } else {
                    r.setAdjust(m)
                    result.success(null)
                }
            }
            "setHeadPose" -> {
                val raw = call.argument<Any>("matrix")
                val ts = (call.argument<Number>("timestampMs") ?: 0).toLong()
                val confidence = call.argument<Number>("confidence")?.toFloat()
                if (raw == null) {
                    r.setHeadPose(null, null, ts)
                    result.success(null)
                } else {
                    val parsed = toFloatArray(raw)
                    val metres = if (call.argument<String>("units") == "m") RenderMath.validated(parsed) else RenderMath.facePoseCmToMetres(parsed)
                    if (metres == null) {
                        result.error("invalid_transform", "The pose matrix is not a finite 4x4 transform.", null)
                    } else {
                        r.setHeadPose(metres, confidence, ts)
                        result.success(null)
                    }
                }
            }
            "configure" -> {
                r.configure(call.argument<Number>("fovY")?.toDouble(), call.argument<Number>("lightIntensity")?.toFloat())
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun availability(): Map<String, Any?> {
        val context = appContext
        val am = context?.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val glEs = am?.deviceConfigurationInfo?.reqGlEsVersion ?: 0
        val ok = glEs >= 0x30000
        return mapOf(
            "available" to ok,
            "reason" to if (ok) null else "unsupported_gles",
            "glEsVersion" to "${glEs shr 16}.${glEs and 0xffff}",
            "filamentVersion" to FILAMENT_VERSION,
            "platform" to "android",
        )
    }

    private fun loadModel(call: MethodCall, result: MethodChannel.Result) {
        val view = active
        val context = appContext
        if (view == null || context == null) {
            result.error("renderer_not_ready", "There is no 3D surface yet.", null)
            return
        }
        val id = call.argument<String>("id")
        val asset = call.argument<String>("asset")
        val file = call.argument<String>("file")
        if (id.isNullOrEmpty() || (asset == null) == (file == null)) {
            result.error("bad_arguments", "Give an id and exactly one of asset or file.", null)
            return
        }
        if (asset != null && !ModelSources.isSafeAssetKey(asset)) {
            result.error("bad_arguments", "That asset key is not an allowed model.", null)
            return
        }
        if (file != null && !ModelSources.isFileAllowed(file, listOf(context.filesDir, context.cacheDir))) {
            result.error("bad_arguments", "That file is outside the app's storage.", null)
            return
        }
        val recenter = call.argument<Boolean>("recenter") ?: false
        val slot = call.argument<String>("slot") ?: FilamentRenderer.MAIN_SLOT
        val fitMap = call.argument<Map<String, Any?>>("fit")
        val profile = FitProfileCodec.fromMap(fitMap)
        if (fitMap != null && profile == null) {
            result.error("bad_arguments", "The fit profile is not valid.", null)
            return
        }
        val startedNs = System.nanoTime()
        val renderer = view.renderer
        io.execute {
            val readStart = System.nanoTime()
            val bytes = try {
                if (asset != null) readAsset(context, asset) else File(file!!).readBytes()
            } catch (_: FileNotFoundException) {
                main.post { result.error("model_missing", "The model file was not found.", null) }
                return@execute
            } catch (e: Exception) {
                main.post { result.error("model_missing", "The model could not be read: ${e.javaClass.simpleName}", null) }
                return@execute
            }
            val check = GlbValidator.validate(bytes)
            if (!check.ok) {
                main.post { result.error(check.problem!!.code, "The file is not a valid GLB (${check.problem}).", null) }
                return@execute
            }
            val buffer = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
            buffer.put(bytes)
            buffer.flip()
            val readMs = (System.nanoTime() - readStart) / 1e6
            renderer.loadModel(slot, id, buffer, readMs, recenter, profile, startedNs, object : LoadCallback {
                override fun onLoaded(info: Map<String, Any?>) = result.success(info)
                override fun onFailed(code: String, message: String?) = result.error(code, message ?: code, null)
            })
        }
    }

    /** Saves the preview + overlay as one JPEG and returns its path (Dart saves it to the gallery and deletes it). */
    private fun captureComposite(background: String?, result: MethodChannel.Result) {
        val context = appContext
        val view = active
        if (context == null) {
            result.error("renderer_not_ready", "There is no app context.", null)
            return
        }
        if (background != null) {
            if (!ModelSources.isImageAllowed(background, listOf(context.filesDir, context.cacheDir))) {
                result.error("bad_arguments", "That photo is outside the app's storage.", null)
                return
            }
            CompositeCapture.captureOverPhoto(view?.textureView, background, context.cacheDir) { r ->
                if (r.path == null) {
                    result.error(r.errorCode ?: "capture_failed", "The photo could not be composed.", null)
                } else {
                    result.success(mapOf("path" to r.path, "width" to r.width, "height" to r.height, "overlayDrawn" to r.overlayDrawn))
                }
            }
            return
        }
        CompositeCapture.capture(view?.textureView, view?.mirrored ?: false, context.cacheDir) { r ->
            if (r.path == null) {
                result.error(r.errorCode ?: "capture_failed", "The photo could not be composed.", null)
            } else {
                result.success(mapOf("path" to r.path, "width" to r.width, "height" to r.height, "overlayDrawn" to r.overlayDrawn))
            }
        }
    }

    /**
     * Prepares a gallery photo for the try-on: upright, bounded, saved, and searched for a face (MediaPipe, IMAGE mode, on the model
     * IO thread). The face is held for `publishStill`. No camera is opened, nothing leaves the device.
     */
    private fun trackStill(path: String?, result: MethodChannel.Result) {
        val context = appContext
        if (context == null || path.isNullOrEmpty()) {
            result.error("bad_arguments", "Give the path of a photo.", null)
            return
        }
        if (android.os.Build.VERSION.SDK_INT < STILL_MIN_SDK) {
            result.error("unsupported_sdk", "Face detection needs Android 9 or newer.", null)
            return
        }
        if (!ModelSources.isImageAllowed(path, listOf(context.filesDir, context.cacheDir))) {
            result.error("bad_arguments", "That photo is outside the app's storage.", null)
            return
        }
        val modelPath = flutterAssets?.getAssetFilePathByName(FACE_MODEL_ASSET)
        if (modelPath == null) {
            result.error("tracker_failed", "The face model is missing.", null)
            return
        }
        stillSample = null
        io.execute {
            val prepared = try {
                com.newlooks.hairbeard.customar.StillPhoto.prepare(File(path), context.cacheDir)
            } catch (_: Throwable) {
                null
            }
            if (prepared == null) {
                main.post { result.error("photo_unreadable", "The photo could not be read.", null) }
                return@execute
            }
            stillCopy?.delete()
            stillCopy = File(prepared.path)
            var tracker: com.newlooks.hairbeard.customar.StillFaceTracker? = null
            try {
                tracker = com.newlooks.hairbeard.customar.StillFaceTracker(context, modelPath)
                val sample = tracker.detect(prepared.bitmap)
                main.post {
                    stillSample = sample
                    result.success(
                        mapOf(
                            "path" to prepared.path,
                            "width" to prepared.width,
                            "height" to prepared.height,
                            "found" to (sample != null),
                            "reason" to if (sample == null) "no_face" else null,
                        ),
                    )
                }
            } catch (t: Throwable) {
                main.post { result.error("tracker_failed", "Face detection failed: ${t.javaClass.simpleName}", null) }
            } finally {
                tracker?.close()
                prepared.bitmap.recycle()
            }
        }
    }

    private fun readAsset(context: Context, key: String): ByteArray {
        val path = flutterAssets?.getAssetFilePathByName(key) ?: throw FileNotFoundException(key)
        return context.assets.open(path).use { it.readBytes() }
    }

    companion object {
        const val CHANNEL = "com.newlooks.hairbeard/customar/renderer"
        const val EVENTS = "com.newlooks.hairbeard/customar/renderer/events"
        const val VIEW_TYPE = "com.newlooks.hairbeard/customar_renderer_surface"
        const val FILAMENT_VERSION = "1.75.1"
        private const val FACE_MODEL_ASSET = "assets/models/face_landmarker.task"

        /** MediaPipe tasks-vision needs Android 9 (API 28). */
        private const val STILL_MIN_SDK = 28
    }
}
