package com.newlooks.hairbeard

import com.newlooks.hairbeard.camerakit.CameraKitPlugin
import com.newlooks.hairbeard.customar.FaceTrackingPlugin
import com.newlooks.hairbeard.customar.render.FilamentRendererPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Snap Camera Kit bridge (MethodChannel + EventChannel + preview platform view).
        flutterEngine.plugins.add(CameraKitPlugin())
        // On-device MediaPipe face tracking (custom AR engine, phase 2). Independent of Camera Kit.
        flutterEngine.plugins.add(FaceTrackingPlugin())
        // Filament 3D renderer (custom AR engine, phase 3): draws on a transparent view above the preview, owns no camera.
        flutterEngine.plugins.add(FilamentRendererPlugin())
    }
}
