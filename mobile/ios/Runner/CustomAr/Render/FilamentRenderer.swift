import Flutter
import QuartzCore
import UIKit

// STATUS: written, NOT compiled (no Xcode on the development machine); the Objective-C++ bridge it drives is syntax-checked
// against the real Filament headers. Mirrors android/.../customar/render/FilamentRenderer.kt. See docs/FILAMENT_3D_RENDERER.md.

/// A transparent, Metal-backed view. Flutter stacks it above the camera preview; it owns no camera.
final class FilamentMetalView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    /// Called on the main thread whenever the drawable size (in pixels) changes.
    var onDrawableSize: ((Int, Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        metalLayer.isOpaque = false
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? UIScreen.main.scale
        contentScaleFactor = scale
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        guard w > 0, h > 0 else { return }
        metalLayer.drawableSize = CGSize(width: w, height: h)
        onDrawableSize?(w, h)
    }
}

/// What the renderer tells its owner (always on the main queue).
protocol FilamentRendererListener: AnyObject {
    func rendererReady(_ info: [String: Any])
    func rendererStats(_ stats: [String: Any])
    func rendererError(code: String, fatal: Bool, detail: String?)
}

/// The native 3D renderer (Filament on Metal). THREADING: every Filament call happens on `queue` (a serial queue); the public
/// methods may be called from the main queue and only post work or store the latest value. Fast-changing inputs (model matrix,
/// head pose) live in lock-protected slots and are applied once per frame.
final class FilamentRenderer {
    private let queue = DispatchQueue(label: "customar.filament", qos: .userInteractive)
    private let bridge = FilamentRenderBridge()
    private weak var listener: FilamentRendererListener?

    private let lock = NSLock()
    private var adjustSlot: [Float]?
    private var poseSlot: (matrix: [Float]?, confidence: Float?, timestampMs: Int64)?
    private var disposed = false
    private let tracker = ArLoadTracker()

    // queue-only state
    private var ready = false
    private var paused = false
    private var width = 0
    private var height = 0
    private var stats = ArRenderStats()
    private var droppedByRenderer: Int64 = 0
    private var poseUpdates: Int64 = 0
    private var lastPoseTimestampMs: Int64 = 0
    private var modelLoaded = false
    private var pending: PendingLoad?
    private var inFlight = false

    private struct PendingLoad {
        let token: Int64
        let id: String
        let startedNs: UInt64
        let readMs: Double
        let parseMs: Double
        let completion: (Result<[String: Any], RendererError>) -> Void
    }

    struct RendererError: Error {
        let code: String
        let message: String?
    }

    private var displayLink: CADisplayLink?

    init(listener: FilamentRendererListener) {
        self.listener = listener
    }

    // MARK: Surface

    /// Called on the main queue with the view's layer once it has a size.
    func attach(layer: CAMetalLayer, width: Int, height: Int) {
        queue.async { [self] in
            guard !disposed else { return }
            var backend: NSString?
            if let error = bridge.setUp(with: layer, width: UInt(width), height: UInt(height), backendName: &backend) {
                notifyError(code: error, fatal: true, detail: "Filament could not start on this device.")
                return
            }
            self.width = width
            self.height = height
            ready = true
            notify { $0.rendererReady(["backend": (backend as String?) ?? "METAL", "featureLevel": "METAL", "width": width, "height": height]) }
            DispatchQueue.main.async { [self] in startDisplayLink() }
        }
    }

    func resize(width: Int, height: Int) {
        queue.async { [self] in
            guard ready, !disposed else { return }
            self.width = width
            self.height = height
            bridge.resizeWidth(UInt(width), height: UInt(height))
        }
    }

    func setActive(_ active: Bool) {
        queue.async { [self] in paused = !active }
        DispatchQueue.main.async { [self] in displayLink?.isPaused = !active }
    }

    // MARK: Inputs

    func setAdjust(_ m: [Float]) { lock.lock(); adjustSlot = m; lock.unlock() }

    func setHeadPose(_ m: [Float]?, confidence: Float?, timestampMs: Int64) {
        lock.lock(); poseSlot = (m, confidence, timestampMs); lock.unlock()
    }

    func setModelVisible(_ v: Bool) { queue.async { [self] in if ready { bridge.setModelVisible(v) } } }
    func setRecenter(_ v: Bool) { queue.async { [self] in if ready { bridge.setRecenter(v) } } }
    func configure(fovY: Double?, lightIntensity: Float?) {
        queue.async { [self] in if ready { bridge.setFovY(fovY ?? -1, lightIntensity: lightIntensity ?? -1) } }
    }

    // MARK: Models

    func loadModel(id: String, data: Data, readMs: Double, recenter: Bool, startedNs: UInt64,
                   completion: @escaping (Result<[String: Any], RendererError>) -> Void) {
        let token = tracker.next()
        queue.async { [self] in
            guard ready, !disposed else { return finish(completion, .failure(.init(code: "renderer_not_ready", message: nil))) }
            guard tracker.isCurrent(token) else { return finish(completion, .failure(.init(code: "superseded", message: nil))) }
            cancelPending(code: "superseded")
            let parseStart = DispatchTime.now().uptimeNanoseconds
            if let error = bridge.beginLoadModel(withId: id, data: data, recenter: recenter) {
                let msg = error == "model_invalid" ? "The glTF could not be parsed." : "The texture decode could not start."
                return finish(completion, .failure(.init(code: error, message: msg)))
            }
            let parseMs = Double(DispatchTime.now().uptimeNanoseconds - parseStart) / 1e6
            pending = PendingLoad(token: token, id: id, startedNs: startedNs, readMs: readMs, parseMs: parseMs, completion: completion)
        }
    }

    func unloadModel() {
        tracker.cancelAll()
        queue.async { [self] in
            cancelPending(code: "superseded")
            if ready { bridge.unloadModel() }
            modelLoaded = false
        }
    }

    private func cancelPending(code: String) {
        guard let p = pending else { return }
        pending = nil
        bridge.cancelPendingLoad()
        finish(p.completion, .failure(.init(code: code, message: nil)))
    }

    private func finish(_ completion: @escaping (Result<[String: Any], RendererError>) -> Void, _ result: Result<[String: Any], RendererError>) {
        DispatchQueue.main.async { completion(result) }
    }

    // MARK: Frames

    private func startDisplayLink() {
        guard displayLink == nil, !disposed else { return }
        let link = CADisplayLink(target: DisplayLinkProxy { [weak self] ts in self?.tick(ts) }, selector: #selector(DisplayLinkProxy.fire(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// Main queue, once per vsync: hand the frame to the render queue unless the previous one is still running.
    private func tick(_ link: CADisplayLink) {
        let nanos = UInt64(link.timestamp * 1e9)
        lock.lock()
        let busy = inFlight
        if !busy { inFlight = true }
        lock.unlock()
        if busy { return }
        queue.async { [self] in
            defer { lock.lock(); inFlight = false; lock.unlock() }
            doFrame(nanos)
        }
    }

    private func doFrame(_ nanos: UInt64) {
        guard ready, !disposed, !paused else { return }
        let t0 = DispatchTime.now().uptimeNanoseconds
        pumpLoad()
        applyPendingInputs()
        let drawn = bridge.renderFrame(atNanos: nanos)
        if !drawn { droppedByRenderer += 1 }
        let now = DispatchTime.now().uptimeNanoseconds
        if let s = stats.frame(nowNs: Int64(now), cpuMs: Double(now - t0) / 1e6, rendered: drawn) { emitStats(s) }
    }

    private func pumpLoad() {
        guard let p = pending else { return }
        guard tracker.isCurrent(p.token) else { return cancelPending(code: "superseded") }
        var info: NSDictionary?
        if bridge.pumpLoad(withInfo: &info) {
            pending = nil
            modelLoaded = true
            var map = (info as? [String: Any]) ?? [:]
            map["loadMs"] = Double(DispatchTime.now().uptimeNanoseconds - p.startedNs) / 1e6
            map["readMs"] = p.readMs
            map["parseMs"] = p.parseMs
            finish(p.completion, .success(map))
        } else if Double(DispatchTime.now().uptimeNanoseconds - p.startedNs) / 1e6 > 30_000 {
            cancelPending(code: "model_load_timeout")
        }
    }

    private func applyPendingInputs() {
        lock.lock()
        let adjust = adjustSlot
        let pose = poseSlot
        adjustSlot = nil
        poseSlot = nil
        lock.unlock()
        if let a = adjust { a.withUnsafeBufferPointer { bridge.setAdjustMatrix($0.baseAddress!) } }
        if let p = pose {
            poseUpdates += 1
            lastPoseTimestampMs = p.timestampMs
            if let m = p.matrix { m.withUnsafeBufferPointer { bridge.setHeadPoseMatrix($0.baseAddress!) } } else { bridge.setHeadPoseMatrix(nil) }
        }
    }

    private func emitStats(_ s: ArRenderStats.Snapshot) {
        let map: [String: Any] = [
            "fps": s.fps, "avgFrameMs": s.avgFrameMs, "maxFrameMs": s.maxFrameMs, "frames": s.frames, "skipped": s.skipped,
            "totalFrames": s.totalFrames, "droppedByRenderer": droppedByRenderer, "modelLoaded": modelLoaded, "loading": pending != nil,
            "poseUpdates": poseUpdates, "lastPoseTimestampMs": lastPoseTimestampMs, "nativeHeapMb": Self.residentMegabytes(),
            "width": width, "height": height,
        ]
        notify { $0.rendererStats(map) }
    }

    private static func residentMegabytes() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
    }

    private func notify(_ body: @escaping (FilamentRendererListener) -> Void) {
        DispatchQueue.main.async { [weak self] in if let l = self?.listener, self?.disposed == false { body(l) } }
    }

    private func notifyError(code: String, fatal: Bool, detail: String?) {
        notify { $0.rendererError(code: code, fatal: fatal, detail: detail) }
    }

    // MARK: Dispose

    /// Stops drawing and releases every GPU resource. Blocks briefly so the Metal objects are gone when it returns.
    func dispose() {
        lock.lock()
        if disposed { lock.unlock(); return }
        disposed = true
        lock.unlock()
        tracker.cancelAll()
        displayLink?.invalidate()
        displayLink = nil
        queue.sync { [self] in
            cancelPending(code: "superseded")
            ready = false
            bridge.tearDown()
        }
    }
}

/// CADisplayLink retains its target; this proxy lets the renderer be released.
private final class DisplayLinkProxy: NSObject {
    private let handler: (CADisplayLink) -> Void
    init(_ handler: @escaping (CADisplayLink) -> Void) { self.handler = handler }
    @objc func fire(_ link: CADisplayLink) { handler(link) }
}
