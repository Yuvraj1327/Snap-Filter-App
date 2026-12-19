package com.newlooks.hairbeard.camerakit

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.snap.camerakit.supported
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Flutter bridge for Snap Camera Kit.
 *
 * MethodChannel [CHANNEL]:
 *  - `availability` -> {available: bool, reason: String?}  (token configured, device supported)
 *  - `prepare` {front: bool} -> {facing, canSwitch}        (camera permission; errors: permission_denied, no_camera)
 *  - `listLenses` -> [{id, groupId, name, iconUrl}]
 *  - `applyLens` {id, groupId} -> bool
 *  - `clearLens` -> bool
 *  - `capture` -> String path of a JPEG with the Lens rendered in
 *  - `release` -> null                                     (frees the camera and every Camera Kit resource)
 * EventChannel [EVENTS]: {type: sessionReady|previewStarted|lensApplied|lensFailed|error, ...}
 * Platform view [VIEW_TYPE]: the live preview; creating it starts the session, disposing it ends it.
 */
class CameraKitPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler, PluginRegistry.RequestPermissionsResultListener {

    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null

    private var activity: Activity? = null
    private var binding: ActivityPluginBinding? = null
    private var host: CameraKitHost? = null
    private val permissionWaiters = mutableListOf<(Boolean) -> Unit>()

    // --------------------------------------------------------------- FlutterPlugin

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
        events = EventChannel(binding.binaryMessenger, EVENTS).also { it.setStreamHandler(this) }
        binding.platformViewRegistry.registerViewFactory(VIEW_TYPE, CameraKitPreviewFactory { host })
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        methods = null
        events = null
        sink = null
    }

    // --------------------------------------------------------------- ActivityAware

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        activity = binding.activity
        binding.addRequestPermissionsResultListener(this)
        host = CameraKitHost(binding.activity, configuredLensGroupIds(binding.activity)) { event -> sink?.success(event) }
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        host?.dispose()
        host = null
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        activity = null
        permissionWaiters.clear()
    }

    // ---------------------------------------------------------------- EventChannel

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    // --------------------------------------------------------------- MethodChannel

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val activity = activity
        val host = host
        if (activity == null || host == null) {
            if (call.method == "availability") result.success(mapOf("available" to false, "reason" to "no_activity"))
            else result.error("no_activity", "No foreground activity.", null)
            return
        }
        when (call.method) {
            "availability" -> result.success(availability(activity))
            "prepare" -> prepare(activity, host, call.argument<Boolean>("front") ?: true, result)
            "listLenses" -> host.listLenses { lenses ->
                if (lenses == null) result.error("session_unavailable", "Camera Kit session is not running.", null)
                else result.success(lenses)
            }
            "applyLens" -> {
                val id = call.argument<String>("id")
                if (id == null) result.error("bad_args", "Missing Lens id.", null)
                else host.applyLens(id, call.argument<String>("groupId")) { ok -> result.success(ok) }
            }
            "clearLens" -> host.clearLens { ok -> result.success(ok) }
            "capture" -> host.capture { path ->
                if (path == null) result.error("capture_failed", "The photo could not be captured.", null)
                else result.success(path)
            }
            "release" -> {
                host.release()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ----------------------------------------------------------------- operations

    /** Camera Kit is usable only with a token, at least one Lens Group, and a supported device. */
    private fun availability(activity: Activity): Map<String, Any?> {
        val reason = when {
            metaString(activity, TOKEN_META).isNullOrBlank() -> "no_token"
            configuredLensGroupIds(activity).isEmpty() -> "no_lens_group"
            !supported(activity) -> "unsupported_device"
            else -> null
        }
        return mapOf("available" to (reason == null), "reason" to reason)
    }

    private fun prepare(activity: Activity, host: CameraKitHost, wantFront: Boolean, result: MethodChannel.Result) {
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
            // If a session is already running (camera flip without rebuilding the view) switch in place.
            host.setFacing(front)
            result.success(mapOf("facing" to if (front) "front" else "back", "canSwitch" to (hasFront && hasBack)))
        }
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

    // --------------------------------------------------------------------- config

    private fun configuredLensGroupIds(activity: Activity): Set<String> =
        metaString(activity, LENS_GROUPS_META).orEmpty()
            .split(',')
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .toSet()

    /** A manifest meta-data string. The token is only checked for presence, never logged or returned. */
    private fun metaString(activity: Activity, key: String): String? {
        val pm = activity.packageManager
        val info = if (Build.VERSION.SDK_INT >= 33) {
            pm.getApplicationInfo(activity.packageName, PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()))
        } else {
            @Suppress("DEPRECATION")
            pm.getApplicationInfo(activity.packageName, PackageManager.GET_META_DATA)
        }
        return info.metaData?.getString(key)
    }

    companion object {
        const val CHANNEL = "com.newlooks.hairbeard/camerakit"
        const val EVENTS = "com.newlooks.hairbeard/camerakit/events"
        const val VIEW_TYPE = "com.newlooks.hairbeard/camerakit_preview"
        private const val TOKEN_META = "com.snap.camerakit.api.token"
        private const val LENS_GROUPS_META = "com.newlooks.hairbeard.camerakit.lens_group_ids"
        private const val REQUEST_CAMERA = 7421
    }
}
