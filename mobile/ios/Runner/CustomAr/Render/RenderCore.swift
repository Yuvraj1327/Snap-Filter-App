import Foundation

// The pure-Foundation half of the iOS 3D renderer (custom AR engine, phase 3): no Filament, no UIKit, so it compiles and is
// tested on the host with `ios/CustomArTests/run_tests.sh`. It mirrors the Kotlin RenderMath / GlbValidator / ModelSources /
// RenderStats so both platforms enforce exactly the same rules.
//
// Conventions (shared with Dart ArTransform3D and Android): column-major 16 numbers `m[col * 4 + row]`, translation in
// m[12...14], right-handed, +Y up, the camera looks down -Z, units are METRES.

enum ArRenderMath {
    static let identity: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
    static let minScale: Float = 1e-4
    static let maxScale: Float = 1e3
    static let cmToM: Float = 0.01

    static func translation(_ x: Float, _ y: Float, _ z: Float) -> [Float] {
        var m = identity
        m[12] = x; m[13] = y; m[14] = z
        return m
    }

    /// `a * b` (apply b first).
    static func multiply(_ a: [Float], _ b: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: 16)
        for col in 0..<4 {
            for row in 0..<4 {
                var sum: Float = 0
                for k in 0..<4 { sum += a[k * 4 + row] * b[col * 4 + k] }
                out[col * 4 + row] = sum
            }
        }
        return out
    }

    /// Accepts a rigid motion with uniform-ish scale: 16 finite numbers, last row [0 0 0 1], basis columns of a usable length.
    /// A bad tracker frame can never reach the GPU as a degenerate model matrix.
    static func validated(_ m: [Float]?) -> [Float]? {
        guard let m = m, m.count == 16, m.allSatisfy({ $0.isFinite }) else { return nil }
        let eps: Float = 1e-3
        if abs(m[3]) > eps || abs(m[7]) > eps || abs(m[11]) > eps || abs(m[15] - 1) > eps { return nil }
        for c in 0..<3 {
            let len = (m[c * 4] * m[c * 4] + m[c * 4 + 1] * m[c * 4 + 1] + m[c * 4 + 2] * m[c * 4 + 2]).squareRoot()
            if len < minScale || len > maxScale { return nil }
        }
        return m
    }

    /// MediaPipe's pose is in centimetres; the renderer and the GLB models are in metres. Rotation and scale are kept and only
    /// the translation is divided by 100 (S(0.01) * P * S(100) = [A | t * 0.01]).
    static func facePoseCmToMetres(_ m: [Float]?) -> [Float]? {
        guard var ok = validated(m) else { return nil }
        ok[12] *= cmToM; ok[13] *= cmToM; ok[14] *= cmToM
        return ok
    }

    /// Floats from whatever the Flutter codec delivered for a Float64List / Float32List / List<double>.
    static func floats(from value: Any?) -> [Float]? {
        if let d = value as? [Double] { return d.map { Float($0) } }
        if let f = value as? [Float] { return f }
        if let n = value as? [NSNumber] { return n.map { $0.floatValue } }
        return nil
    }
}

/// A cheap structural check of a GLB before its bytes go to Filament's native loader (magic, version, declared length, the
/// first chunk). It does not parse the JSON; Filament does and returns nil on failure.
enum GlbValidator {
    enum Problem: String {
        case tooSmall, badMagic, badVersion, lengthMismatch, noJsonChunk, tooLarge

        var code: String { self == .tooLarge ? "model_too_large" : "model_invalid" }
    }

    struct Result {
        let problem: Problem?
        let declaredLength: Int
        var ok: Bool { problem == nil }
    }

    static let maxBytes = 64 * 1024 * 1024
    private static let magic: UInt32 = 0x46546C67
    private static let jsonChunk: UInt32 = 0x4E4F534A

    static func validate(_ data: Data) -> Result {
        if data.count > maxBytes { return Result(problem: .tooLarge, declaredLength: 0) }
        if data.count < 20 { return Result(problem: .tooSmall, declaredLength: 0) }
        func u32(_ offset: Int) -> UInt32 {
            let i = data.startIndex + offset
            return UInt32(data[i]) | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]) << 16 | UInt32(data[i + 3]) << 24
        }
        if u32(0) != magic { return Result(problem: .badMagic, declaredLength: 0) }
        if u32(4) != 2 { return Result(problem: .badVersion, declaredLength: 0) }
        let length = Int(u32(8))
        if length < 20 || length > data.count { return Result(problem: .lengthMismatch, declaredLength: 0) }
        let chunkLength = Int(u32(12))
        if u32(16) != jsonChunk { return Result(problem: .noJsonChunk, declaredLength: 0) }
        if chunkLength < 2 || 20 + chunkLength > length { return Result(problem: .lengthMismatch, declaredLength: 0) }
        return Result(problem: nil, declaredLength: length)
    }
}

/// Where a model may be loaded from: Flutter asset keys under `assets/models/`, or `.glb` files inside the app's own storage.
enum ArModelSources {
    private static let assetPrefix = "assets/models/"

    static func isSafeAssetKey(_ key: String?) -> Bool {
        guard let key = key, key.hasPrefix(assetPrefix) else { return false }
        if key.contains("..") || key.contains("\\") || key.contains("\0") { return false }
        let lower = key.lowercased()
        return lower.hasSuffix(".glb") || lower.hasSuffix(".gltf")
    }

    static func isFileAllowed(_ path: String?, allowedDirs: [URL]) -> Bool {
        guard let path = path, !path.isEmpty, path.lowercased().hasSuffix(".glb") else { return false }
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        return allowedDirs.contains { dir in
            let base = dir.resolvingSymlinksInPath().standardizedFileURL.path
            return file.hasPrefix(base + "/")
        }
    }
}

/// Rolling render statistics over fixed windows; the clock is injected. Not thread-safe: it lives on the render queue.
struct ArRenderStats {
    struct Snapshot {
        let fps: Double
        let avgFrameMs: Double
        let maxFrameMs: Double
        let frames: Int
        let skipped: Int
        let totalFrames: Int64
    }

    private let windowNs: Int64
    private var windowStart: Int64 = -1
    private var frames = 0
    private var skipped = 0
    private var sumMs = 0.0
    private var maxMs = 0.0
    private var total: Int64 = 0

    init(windowNs: Int64 = 1_000_000_000) { self.windowNs = windowNs }

    /// Records one finished frame; returns a snapshot when a window just closed.
    mutating func frame(nowNs: Int64, cpuMs: Double, rendered: Bool) -> Snapshot? {
        if windowStart < 0 { windowStart = nowNs }
        if rendered {
            frames += 1; total += 1; sumMs += cpuMs
            if cpuMs > maxMs { maxMs = cpuMs }
        } else {
            skipped += 1
        }
        let elapsed = nowNs - windowStart
        if elapsed < windowNs { return nil }
        let snap = Snapshot(fps: Double(frames) * 1e9 / Double(elapsed), avgFrameMs: frames == 0 ? 0 : sumMs / Double(frames),
                            maxFrameMs: maxMs, frames: frames, skipped: skipped, totalFrames: total)
        windowStart = nowNs; frames = 0; skipped = 0; sumMs = 0; maxMs = 0
        return snap
    }

    mutating func reset() { windowStart = -1; frames = 0; skipped = 0; sumMs = 0; maxMs = 0 }
}

/// Latest-wins token for model loads.
final class ArLoadTracker {
    private let lock = NSLock()
    private var current: Int64 = 0

    func next() -> Int64 { lock.lock(); defer { lock.unlock() }; current += 1; return current }
    func isCurrent(_ token: Int64) -> Bool { lock.lock(); defer { lock.unlock() }; return token == current }
    func cancelAll() { lock.lock(); current += 1; lock.unlock() }
}
