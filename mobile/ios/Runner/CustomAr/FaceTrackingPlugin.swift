import AVFoundation
import Flutter
import UIKit

// STATUS: written, NOT compiled (no Xcode on the development machine). Same channel contract as the Android plugin; see
// docs/MEDIAPIPE_FACE_TRACKING.md. Registered from AppDelegate.swift.
//
// MethodChannel com.newlooks.hairbeard/customar/tracking:
//   availability -> {available, reason?, platform}
//   start {front, config} -> {facing, canSwitch, requestedDelegate}   errors: permission_denied, no_camera, model_failed,
//                                                                      camera_failed, unsupported_ios
//   stop -> nil
// EventChannel .../tracking/events: ready | frame (schema 1) | error
// Platform view com.newlooks.hairbeard/customar_tracking_preview: the live preview of the same camera session.

final class FaceTrackingPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    static let channelName = "com.newlooks.hairbeard/customar/tracking"
    static let eventsName = "com.newlooks.hairbeard/customar/tracking/events"
    static let viewType = "com.newlooks.hairbeard/customar_tracking_preview"
    private static let modelAsset = "assets/models/face_landmarker.task"

    private let registrar: FlutterPluginRegistrar
    private var sink: FlutterEventSink?
    private var session: FaceTrackingSession?
    private let previews = NSHashTable<TrackingPreviewView>.weakObjects()

    init(registrar: FlutterPluginRegistrar) {
        self.registrar = registrar
        super.init()
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let plugin = FaceTrackingPlugin(registrar: registrar)
        let methods = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(plugin, channel: methods)
        FlutterEventChannel(name: eventsName, binaryMessenger: registrar.messenger()).setStreamHandler(plugin)
        registrar.register(TrackingPreviewFactory(plugin: plugin), withId: viewType)
    }

    // MARK: Events

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sink = nil
        return nil
    }

    private func send(_ event: [String: Any?]) {
        guard let sink = sink else { return }
        sink(FaceTrackingPlugin.encode(event))
    }

    /// Dictionaries with `[Float]` / nil become what the standard codec understands: Float32List and null.
    static func encode(_ value: Any?) -> Any {
        switch value {
        case nil: return NSNull()
        case let v as [Float]: return FlutterStandardTypedData(float32: v.withUnsafeBufferPointer { Data(buffer: $0) })
        case let v as [String: Any?]: return v.mapValues { encode($0) }
        case let v as [String: Any]: return v.mapValues { encode($0) }
        case let v?: return v
        }
    }

    // MARK: Methods

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "availability":
            #if canImport(MediaPipeTasksVision)
            let hasCamera = FaceTrackingSession.hasCamera(front: true) || FaceTrackingSession.hasCamera(front: false)
            result(["available": hasCamera, "reason": hasCamera ? NSNull() : "no_camera", "platform": "ios"])
            #else
            // The MediaPipe pod is not part of this build.
            result(["available": false, "reason": "unsupported_ios", "platform": "ios"])
            #endif
        case "start":
            let args = call.arguments as? [String: Any]
            start(front: (args?["front"] as? Bool) ?? true, configMap: args?["config"] as? [String: Any], result: result)
        case "stop":
            stopSession()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func start(front wantFront: Bool, configMap: [String: Any]?, result: @escaping FlutterResult) {
        let hasFront = FaceTrackingSession.hasCamera(front: true)
        let hasBack = FaceTrackingSession.hasCamera(front: false)
        if !hasFront && !hasBack {
            result(FlutterError(code: "no_camera", message: "No camera was found on this device.", details: nil))
            return
        }
        let front = wantFront ? hasFront : !hasBack
        requestCameraAccess { granted in
            guard granted else {
                result(FlutterError(code: "permission_denied", message: "Camera access was denied.", details: nil))
                return
            }
            self.stopSession()
            let key = self.registrar.lookupKey(forAsset: FaceTrackingPlugin.modelAsset)
            guard let modelPath = Bundle.main.path(forResource: key, ofType: nil) else {
                result(FlutterError(code: "model_failed", message: "The face model is missing.", details: nil))
                return
            }
            let config = TrackingConfig.fromMap(configMap)
            let created = FaceTrackingSession(modelPath: modelPath, config: config) { [weak self] event in
                DispatchQueue.main.async { self?.send(event) }
            }
            self.session = created
            self.previews.allObjects.forEach { $0.attach(created.captureSession) }
            created.start(front: front) { error in
                DispatchQueue.main.async {
                    if let error = error {
                        self.stopSession()
                        result(FlutterError(code: error.rawValue, message: "Face tracking could not start.", details: nil))
                    } else {
                        result(["facing": front ? "front" : "back", "canSwitch": hasFront && hasBack, "requestedDelegate": config.delegate])
                    }
                }
            }
        }
    }

    private func stopSession() {
        previews.allObjects.forEach { $0.attach(nil) }
        session?.shutdown()
        session = nil
    }

    private func requestCameraAccess(_ done: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: done(true)
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { done(ok) } }
        default: done(false)
        }
    }

    // MARK: Preview

    func previewCreated(_ view: TrackingPreviewView) {
        previews.add(view)
        if let s = session { view.attach(s.captureSession) }
    }
}

/// The live camera preview: an AVCaptureVideoPreviewLayer on the tracking session (it never opens a camera of its own).
final class TrackingPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    private var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        previewLayer.videoGravity = .resizeAspectFill
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func attach(_ session: AVCaptureSession?) {
        previewLayer.session = session
    }
}

private final class TrackingPreviewPlatformView: NSObject, FlutterPlatformView {
    let preview = TrackingPreviewView(frame: .zero)
    func view() -> UIView { preview }
}

private final class TrackingPreviewFactory: NSObject, FlutterPlatformViewFactory {
    private weak var plugin: FaceTrackingPlugin?

    init(plugin: FaceTrackingPlugin) {
        self.plugin = plugin
        super.init()
    }

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        let platformView = TrackingPreviewPlatformView()
        platformView.preview.frame = frame
        plugin?.previewCreated(platformView.preview)
        return platformView
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }
}
