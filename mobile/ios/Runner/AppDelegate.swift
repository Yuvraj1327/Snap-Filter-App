import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // On-device face tracking (custom AR engine, phase 2). Independent of every other camera plugin.
    if let registrar = self.registrar(forPlugin: "FaceTrackingPlugin") {
      FaceTrackingPlugin.register(with: registrar)
    }
    // Filament 3D renderer (custom AR engine, phase 3): draws on a transparent view above the preview, owns no camera.
    if let registrar = self.registrar(forPlugin: "FilamentRendererPlugin") {
      FilamentRendererPlugin.register(with: registrar)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
