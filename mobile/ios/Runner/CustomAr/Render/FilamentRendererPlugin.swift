import Flutter
import UIKit

// STATUS: written, NOT compiled (no Xcode on the development machine). Same channel contract as the Android plugin
// (FilamentRendererPlugin.kt); see docs/FILAMENT_3D_RENDERER.md. Registered from AppDelegate.swift.
//
// MethodChannel com.newlooks.hairbeard/customar/renderer (schema 1):
//   availability -> {available, reason?, filamentVersion, platform}
//   loadModel {id, asset | file, recenter} -> {id, loadMs, readMs, parseMs, entities, renderables, center, halfExtent}
//       errors: renderer_not_ready, model_missing, model_invalid, model_too_large, model_load_failed, model_load_timeout,
//               superseded, bad_arguments
//   unloadModel, setVisible {visible}, setActive {active}, setMirrored {mirrored}, setRecenter {recenter}
//   setTransform {matrix: 16 doubles, metres, column-major} -> invalid_transform on a bad matrix
//   setHeadPose {matrix?: 16 doubles, units: "cm"|"m", confidence?, timestampMs}   (no matrix clears it)
//   configure {fovY?, lightIntensity?}
// EventChannel .../renderer/events: ready | stats | error
// Platform view com.newlooks.hairbeard/customar_renderer_surface: the transparent Metal surface (one renderer at a time).
//
// It owns NO camera: the camera and the tracking stay in FaceTrackingPlugin (phase 2).

final class FilamentRendererPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, FilamentRendererListener {
    static let channelName = "com.newlooks.hairbeard/customar/renderer"
    static let eventsName = "com.newlooks.hairbeard/customar/renderer/events"
    static let viewType = "com.newlooks.hairbeard/customar_renderer_surface"

    private let registrar: FlutterPluginRegistrar
    private var sink: FlutterEventSink?
    fileprivate var active: RendererSurface?
    private let io = DispatchQueue(label: "customar.model-io", qos: .userInitiated)

    init(registrar: FlutterPluginRegistrar) {
        self.registrar = registrar
        super.init()
    }

    static func register(with registrar: FlutterPluginRegistrar) {
        let plugin = FilamentRendererPlugin(registrar: registrar)
        let methods = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(plugin, channel: methods)
        FlutterEventChannel(name: eventsName, binaryMessenger: registrar.messenger()).setStreamHandler(plugin)
        registrar.register(RendererSurfaceFactory(plugin: plugin), withId: viewType)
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

    func rendererReady(_ info: [String: Any]) { sink?(info.merging(["type": "ready"]) { $1 }) }
    func rendererStats(_ stats: [String: Any]) { sink?(stats.merging(["type": "stats"]) { $1 }) }
    func rendererError(code: String, fatal: Bool, detail: String?) {
        sink?(["type": "error", "code": code, "fatal": fatal, "detail": detail as Any])
    }

    // MARK: Calls

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "availability":
            // Metal is present on every iOS device the app supports (iOS 15.5+).
            result(["available": true, "reason": NSNull(), "filamentVersion": FilamentRenderBridge.filamentVersion(), "platform": "ios"])
        case "loadModel":
            loadModel(args, result)
        default:
            guard let surface = active else {
                return result(FlutterError(code: "renderer_not_ready", message: "There is no 3D surface yet.", details: nil))
            }
            handleOnSurface(surface, call.method, args, result)
        }
    }

    private func handleOnSurface(_ surface: RendererSurface, _ method: String, _ args: [String: Any], _ result: FlutterResult) {
        let r = surface.renderer
        switch method {
        case "unloadModel": r.unloadModel(); result(nil)
        case "setVisible": r.setModelVisible(args["visible"] as? Bool ?? true); result(nil)
        case "setActive": r.setActive(args["active"] as? Bool ?? true); result(nil)
        case "setRecenter": r.setRecenter(args["recenter"] as? Bool ?? false); result(nil)
        case "setMirrored":
            // The renderer draws in the un-mirrored image space; the whole overlay is flipped, exactly like the preview.
            surface.metalView.transform = (args["mirrored"] as? Bool ?? false) ? CGAffineTransform(scaleX: -1, y: 1) : .identity
            result(nil)
        case "setTransform":
            guard let m = ArRenderMath.validated(ArRenderMath.floats(from: unwrapTyped(args["matrix"]))) else {
                return result(FlutterError(code: "invalid_transform", message: "The matrix is not a finite 4x4 transform.", details: nil))
            }
            r.setAdjust(m)
            result(nil)
        case "setHeadPose":
            let ts = (args["timestampMs"] as? NSNumber)?.int64Value ?? 0
            let confidence = (args["confidence"] as? NSNumber)?.floatValue
            guard let raw = unwrapTyped(args["matrix"]) else {
                r.setHeadPose(nil, confidence: nil, timestampMs: ts)
                return result(nil)
            }
            let parsed = ArRenderMath.floats(from: raw)
            let metres = (args["units"] as? String) == "m" ? ArRenderMath.validated(parsed) : ArRenderMath.facePoseCmToMetres(parsed)
            guard let m = metres else {
                return result(FlutterError(code: "invalid_transform", message: "The pose matrix is not a finite 4x4 transform.", details: nil))
            }
            r.setHeadPose(m, confidence: confidence, timestampMs: ts)
            result(nil)
        case "configure":
            r.configure(fovY: (args["fovY"] as? NSNumber)?.doubleValue, lightIntensity: (args["lightIntensity"] as? NSNumber)?.floatValue)
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    /// Dart sends a Float64List as FlutterStandardTypedData on iOS.
    private func unwrapTyped(_ value: Any?) -> Any? {
        if let typed = value as? FlutterStandardTypedData {
            switch typed.type {
            case .float64: return typed.data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
            case .float32: return typed.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            default: return nil
            }
        }
        if value is NSNull { return nil }
        return value
    }

    private func loadModel(_ args: [String: Any], _ result: @escaping FlutterResult) {
        guard let surface = active else {
            return result(FlutterError(code: "renderer_not_ready", message: "There is no 3D surface yet.", details: nil))
        }
        let id = args["id"] as? String
        let asset = args["asset"] as? String
        let file = args["file"] as? String
        guard let id = id, !id.isEmpty, (asset == nil) != (file == nil) else {
            return result(FlutterError(code: "bad_arguments", message: "Give an id and exactly one of asset or file.", details: nil))
        }
        if let asset = asset, !ArModelSources.isSafeAssetKey(asset) {
            return result(FlutterError(code: "bad_arguments", message: "That asset key is not an allowed model.", details: nil))
        }
        let allowed = [FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first, FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first].compactMap { $0 }
        if let file = file, !ArModelSources.isFileAllowed(file, allowedDirs: allowed) {
            return result(FlutterError(code: "bad_arguments", message: "That file is outside the app's storage.", details: nil))
        }
        let recenter = args["recenter"] as? Bool ?? false
        let startedNs = DispatchTime.now().uptimeNanoseconds
        let renderer = surface.renderer
        let path: String? = asset.flatMap { key in
            let lookup = registrar.lookupKey(forAsset: key)
            return Bundle.main.path(forResource: lookup, ofType: nil)
        } ?? file
        io.async {
            let readStart = DispatchTime.now().uptimeNanoseconds
            guard let path = path, let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else {
                return DispatchQueue.main.async { result(FlutterError(code: "model_missing", message: "The model file was not found.", details: nil)) }
            }
            let check = GlbValidator.validate(data)
            if let problem = check.problem {
                return DispatchQueue.main.async { result(FlutterError(code: problem.code, message: "The file is not a valid GLB (\(problem)).", details: nil)) }
            }
            let readMs = Double(DispatchTime.now().uptimeNanoseconds - readStart) / 1e6
            renderer.loadModel(id: id, data: data, readMs: readMs, recenter: recenter, startedNs: startedNs) { outcome in
                switch outcome {
                case .success(let info): result(info)
                case .failure(let e): result(FlutterError(code: e.code, message: e.message ?? e.code, details: nil))
                }
            }
        }
    }
}

/// One transparent surface = one renderer. Disposing the view releases every GPU resource.
final class RendererSurface: NSObject, FlutterPlatformView {
    let metalView = FilamentMetalView(frame: .zero)
    let renderer: FilamentRenderer
    private var attached = false
    private weak var plugin: FilamentRendererPlugin?

    init(plugin: FilamentRendererPlugin) {
        self.plugin = plugin
        renderer = FilamentRenderer(listener: plugin)
        super.init()
        metalView.onDrawableSize = { [weak self] w, h in
            guard let self = self else { return }
            if !self.attached {
                self.attached = true
                self.renderer.attach(layer: self.metalView.metalLayer, width: w, height: h)
            } else {
                self.renderer.resize(width: w, height: h)
            }
        }
    }

    func view() -> UIView { metalView }

    deinit {
        renderer.dispose()
        if plugin?.active === self { plugin?.active = nil }
    }
}

final class RendererSurfaceFactory: NSObject, FlutterPlatformViewFactory {
    private weak var plugin: FilamentRendererPlugin?

    init(plugin: FilamentRendererPlugin) {
        self.plugin = plugin
        super.init()
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        // A newer view replaces an older one: only one GPU context at a time.
        plugin?.active?.renderer.dispose()
        let surface = RendererSurface(plugin: plugin!)
        plugin?.active = surface
        return surface
    }
}
