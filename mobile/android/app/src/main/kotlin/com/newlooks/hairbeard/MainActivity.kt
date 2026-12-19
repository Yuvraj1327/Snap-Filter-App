package com.newlooks.hairbeard

import com.newlooks.hairbeard.camerakit.CameraKitPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Snap Camera Kit bridge (MethodChannel + EventChannel + preview platform view).
        flutterEngine.plugins.add(CameraKitPlugin())
    }
}
