package com.newlooks.hairbeard.customar

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Flutter bridge for the on-device MediaPipe face tracking (custom AR engine, phase 2). Independent of Camera Kit and of
 * the 2D engine's camera plugin.
 *
 * MethodChannel [CHANNEL]:
 *  - `availability` -> {available, reason?, sdkInt, platform}   (reasons: unsupported_sdk, no_camera)
 *  - `start` {front: bool, config: {...}} -> {facing, canSwitch, delegate, requestedDelegate, delegateFellBack}
 *        errors: permission_denied, no_camera, session_busy, model_failed, camera_failed, unsupported_sdk
 *  - `stop` -> null                                            (frees the camera, the model and every thread)
 * EventChannel [EVENTS]: {type: ready|frame|error, ...}, see [TrackingEvents] for the `frame` schema.
 * Platform view [VIEW_TYPE]: the live preview of the same camera session.
 *
 * MediaPipe's tasks-vision needs Android 9 (API 28); the app's minSdk is 24, so every MediaPipe class is only touched
 * after the SDK check in `availability` / `start`.
 */
class FaceTrackingPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler, PluginRegistry.RequestPermissionsResultListener {

    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var flutterAssets: FlutterPlugin.FlutterAssets? = null

    private var activity: Activity? = null
    private var binding: ActivityPluginBinding? = null
    private var session: FaceTrackingSession? = null
    private var previewView: PreviewView? = null
    private val permissionWaiters = mutableListOf<(Boolean) -> Unit>()
    private var fullDetail = true

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        flutterAssets = binding.flutterAssets
        methods = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
        events = EventChannel(binding.binaryMessenger, EVENTS).also { it.setStreamHandler(this) }
        binding.platformViewRegistry.registerViewFactory(
            VIEW_TYPE,
            FaceTrackingPreviewFactory(
                onCreated = { view ->
                    previewView = view
                    ArViews.setPreview(view)
                    session?.attachPreview(view)
                },
                onDisposed = { view ->
                    session?.detachPreview(view)
                    if (previewView === view) {
                        previewView = null
                        ArViews.setPreview(null)
                    }
                },
            ),
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        methods = null
        events = null
        sink = null
        flutterAssets = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        activity = binding.activity
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        stopSession()
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        activity = null
        permissionWaiters.clear()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val activity = activity
        if (activity == null) {
            if (call.method == "availability") result.success(mapOf("available" to false, "reason" to "no_activity", "platform" to "android"))
            else result.error("no_activity", "No foreground activity.", null)
            return
        }
        when (call.method) {
            "availability" -> result.success(availability(activity))
            "start" -> start(activity, call.argument<Boolean>("front") ?: true, call.argument<Map<String, Any?>>("config"), result)
            "stop" -> {
                stopSession()
                result.success(null)
            }
            "setDetail" -> {
                // Phase 4: the camera screen only needs status/pose; the debug views ask for the landmark arrays.
                fullDetail = call.argument<Boolean>("full") ?: true
                session?.fullDetail = fullDetail
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun availability(activity: Activity): Map<String, Any?> {
        val pm = activity.packageManager
        val reason = when {
            Build.VERSION.SDK_INT < MIN_SDK -> "unsupported_sdk"
            !pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY) -> "no_camera"
            else -> null
        }
        return mapOf("available" to (reason == null), "reason" to reason, "sdkInt" to Build.VERSION.SDK_INT, "platform" to "android")
    }

    private fun start(activity: Activity, wantFront: Boolean, configMap: Map<String, Any?>?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < MIN_SDK) {
            result.error("unsupported_sdk", "Face tracking needs Android 9 or newer.", null)
            return
        }
        val pm = activity.packageManager
        val hasFront = pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_FRONT)
        val hasBack = pm.hasSystemFeature(PackageManager.FEATURE_CAMERA)
        if (!hasFront && !hasBack) {
            result.error("no_camera", "No camera was found on this device.", null)
            return
        }
        val front = if (wantFront) hasFront else !hasBack
        ensureCameraPermission(activity) { granted ->
            if (!granted) {
                result.error("permission_denied", "Camera access was denied.", null)
                return@ensureCameraPermission
            }
            // The native guard: Camera Kit (or an older tracking session) must not hold the camera.
            stopSession()
            if (!ArSessionRegistry.tryAcquire(ArSessionRegistry.FACE_TRACKING)) {
                result.error("session_busy", "Another camera session is active.", null)
                return@ensureCameraPermission
            }
            val config = TrackingConfig.fromMap(configMap)
            val modelPath = flutterAssets?.getAssetFilePathByName(MODEL_ASSET)
            if (modelPath == null) {
                ArSessionRegistry.release(ArSessionRegistry.FACE_TRACKING)
                result.error("model_failed", "The face model is missing.", null)
                return@ensureCameraPermission
            }
            val created = FaceTrackingSession(activity, modelPath, config) { event -> sink?.success(event) }
            fullDetail = (configMap?.get("detail") as? String) != "status"
            created.fullDetail = fullDetail
            session = created
            previewView?.let { created.attachPreview(it) }
            created.start(front) { error ->
                if (error != null) {
                    stopSession()
                    result.error(error, "Face tracking could not start.", null)
                } else {
                    result.success(
                        mapOf(
                            "facing" to if (front) "front" else "back",
                            "canSwitch" to (hasFront && hasBack),
                            "requestedDelegate" to config.delegate,
                        ),
                    )
                }
            }
        }
    }

    private fun stopSession() {
        session?.shutdown()
        session = null
        ArSessionRegistry.release(ArSessionRegistry.FACE_TRACKING)
    }

    private fun ensureCameraPermission(activity: Activity, onResult: (Boolean) -> Unit) {
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            onResult(true)
            return
        }
        val firstRequest = permissionWaiters.isEmpty()
        permissionWaiters.add(onResult)
        if (firstRequest) ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.CAMERA), REQUEST_CAMERA)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CAMERA) return false
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        val waiting = permissionWaiters.toList()
        permissionWaiters.clear()
        waiting.forEach { it(granted) }
        return true
    }

    companion object {
        const val CHANNEL = "com.newlooks.hairbeard/customar/tracking"
        const val EVENTS = "com.newlooks.hairbeard/customar/tracking/events"
        const val VIEW_TYPE = "com.newlooks.hairbeard/customar_tracking_preview"
        private const val MODEL_ASSET = "assets/models/face_landmarker.task"
        private const val MIN_SDK = 28
        private const val REQUEST_CAMERA = 7422
    }
}
