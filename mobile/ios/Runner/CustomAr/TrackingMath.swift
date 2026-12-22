import Foundation

// Pure maths and logic for on-device face tracking. Foundation only (no UIKit, AVFoundation, Flutter or MediaPipe), so it
// can be compiled and unit-tested anywhere Swift runs. This is a line-for-line port of the Kotlin code in
// android/.../customar/{TrackingMath,OneEuroFilter,TrackingConfig,TrackingPipeline,TrackingEvents}.kt: both platforms must
// produce the same numbers for the same input (see docs/MEDIAPIPE_FACE_TRACKING.md).
//
// Conventions (MediaPipe face geometry): the facial transformation matrix maps the canonical face (centimetres, +X to the
// face's right, +Y up, +Z out of the face) into a right-handed OpenGL-style camera space (+X right, +Y up, camera looks
// down -Z), uniform scale + rotation + translation, last row [0 0 0 1], 63 degree vertical field of view.
// Matrices are always handed out COLUMN-MAJOR (element (row r, column c) at index c * 4 + r).

enum PoseMath {
    private static let eps: Float = 1e-3

    struct Pose: Equatable {
        /// Rotation about Y. Positive = the nose turns towards image right (un-mirrored image).
        var yaw: Double
        /// Positive = the face looks up.
        var pitch: Double
        /// Positive = the head tilts counter-clockwise in the un-mirrored image.
        var roll: Double
        var scale: Double
        var tx: Double
        var ty: Double
        var tz: Double
    }

    /// Column-major 4x4 matrix, or nil if `m` is not a valid similarity transform (row-major input is transposed).
    static func normalizeMatrix(_ m: [Float]?) -> [Float]? {
        guard let m = m, m.count == 16, m.allSatisfy({ $0.isFinite }) else { return nil }
        if abs(m[15] - 1) > eps { return nil }
        let colMajor = abs(m[3]) < eps && abs(m[7]) < eps && abs(m[11]) < eps
        let rowMajor = abs(m[12]) < eps && abs(m[13]) < eps && abs(m[14]) < eps
        let out: [Float]
        if colMajor {
            out = m
        } else if rowMajor {
            out = (0..<16).map { i in m[(i % 4) * 4 + i / 4] }
        } else {
            return nil
        }
        let s = columnLength(out, 0)
        return (s.isFinite && s > 1e-6) ? out : nil
    }

    private static func columnLength(_ m: [Float], _ c: Int) -> Float {
        let a = m[c * 4], b = m[c * 4 + 1], d = m[c * 4 + 2]
        return (a * a + b * b + d * d).squareRoot()
    }

    static func poseOf(_ m: [Float]) -> Pose {
        let s = Double(columnLength(m, 0))
        func r(_ row: Int, _ col: Int) -> Double { Double(m[col * 4 + row]) / s }
        let fx = r(0, 2), fy = r(1, 2), fz = r(2, 2)
        let yaw = atan2(fx, fz)
        let pitch = asin(min(1.0, max(-1.0, fy)))
        // R = Ry(yaw) * Rx(phi) * Rz(roll), phi = -pitch  =>  Rz = Rx(-phi) * Ry(-yaw) * R
        let phi = -pitch
        let cy = cos(-yaw), sy = sin(-yaw)
        let cx = cos(-phi), sx = sin(-phi)
        let c0 = [r(0, 0), r(1, 0), r(2, 0)]
        let ry = [cy * c0[0] + sy * c0[2], c0[1], -sy * c0[0] + cy * c0[2]]
        let rz = [ry[0], cx * ry[1] - sx * ry[2], sx * ry[1] + cx * ry[2]]
        let roll = atan2(rz[1], rz[0])
        return Pose(
            yaw: yaw * 180 / .pi, pitch: pitch * 180 / .pi, roll: roll * 180 / .pi,
            scale: s, tx: Double(m[12]), ty: Double(m[13]), tz: Double(m[14]))
    }

    /// Inverse of `poseOf` (angles in degrees). Used by tests.
    static func matrixOf(yawDeg: Double, pitchDeg: Double, rollDeg: Double, scale: Double, tx: Double, ty: Double, tz: Double) -> [Float] {
        let ps = yawDeg * .pi / 180, ph = -pitchDeg * .pi / 180, th = rollDeg * .pi / 180
        let ry = [[cos(ps), 0, sin(ps)], [0, 1, 0], [-sin(ps), 0, cos(ps)]]
        let rx = [[1, 0, 0], [0, cos(ph), -sin(ph)], [0, sin(ph), cos(ph)]]
        let rz = [[cos(th), -sin(th), 0], [sin(th), cos(th), 0], [0, 0, 1]]
        let r = mul(mul(ry, rx), rz)
        var out = [Float](repeating: 0, count: 16)
        for row in 0..<3 { for col in 0..<3 { out[col * 4 + row] = Float(r[row][col] * scale) } }
        out[12] = Float(tx); out[13] = Float(ty); out[14] = Float(tz); out[15] = 1
        return out
    }

    private static func mul(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
        var out = [[Double]](repeating: [Double](repeating: 0, count: 3), count: 3)
        for i in 0..<3 {
            for j in 0..<3 {
                var sum = 0.0
                for k in 0..<3 { sum += a[i][k] * b[k][j] }
                out[i][j] = sum
            }
        }
        return out
    }

    /// Unit quaternion (x, y, z, w) of the rotation part.
    static func quaternionOf(_ m: [Float]) -> [Double] {
        let s = Double(columnLength(m, 0))
        func r(_ row: Int, _ col: Int) -> Double { Double(m[col * 4 + row]) / s }
        let m00 = r(0, 0), m01 = r(0, 1), m02 = r(0, 2)
        let m10 = r(1, 0), m11 = r(1, 1), m12 = r(1, 2)
        let m20 = r(2, 0), m21 = r(2, 1), m22 = r(2, 2)
        let trace = m00 + m11 + m22
        var q = [Double](repeating: 0, count: 4)
        if trace > 0 {
            let k = (trace + 1).squareRoot() * 2
            q[3] = 0.25 * k; q[0] = (m21 - m12) / k; q[1] = (m02 - m20) / k; q[2] = (m10 - m01) / k
        } else if m00 > m11 && m00 > m22 {
            let k = (1 + m00 - m11 - m22).squareRoot() * 2
            q[3] = (m21 - m12) / k; q[0] = 0.25 * k; q[1] = (m01 + m10) / k; q[2] = (m02 + m20) / k
        } else if m11 > m22 {
            let k = (1 + m11 - m00 - m22).squareRoot() * 2
            q[3] = (m02 - m20) / k; q[0] = (m01 + m10) / k; q[1] = 0.25 * k; q[2] = (m12 + m21) / k
        } else {
            let k = (1 + m22 - m00 - m11).squareRoot() * 2
            q[3] = (m10 - m01) / k; q[0] = (m02 + m20) / k; q[1] = (m12 + m21) / k; q[2] = 0.25 * k
        }
        return normalize(q)
    }

    static func normalize(_ q: [Double]) -> [Double] {
        let n = (q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]).squareRoot()
        return n < 1e-12 ? [0, 0, 0, 1] : q.map { $0 / n }
    }

    /// Column-major similarity matrix from a unit quaternion (x, y, z, w), uniform scale and translation.
    static func matrixFrom(_ q: [Double], scale: Double, tx: Double, ty: Double, tz: Double) -> [Float] {
        let x = q[0], y = q[1], z = q[2], w = q[3]
        var out = [Float](repeating: 0, count: 16)
        let r00 = 1 - 2 * (y * y + z * z), r01 = 2 * (x * y - z * w), r02 = 2 * (x * z + y * w)
        let r10 = 2 * (x * y + z * w), r11 = 1 - 2 * (x * x + z * z), r12 = 2 * (y * z - x * w)
        let r20 = 2 * (x * z - y * w), r21 = 2 * (y * z + x * w), r22 = 1 - 2 * (x * x + y * y)
        out[0] = Float(r00 * scale); out[1] = Float(r10 * scale); out[2] = Float(r20 * scale)
        out[4] = Float(r01 * scale); out[5] = Float(r11 * scale); out[6] = Float(r21 * scale)
        out[8] = Float(r02 * scale); out[9] = Float(r12 * scale); out[10] = Float(r22 * scale)
        out[12] = Float(tx); out[13] = Float(ty); out[14] = Float(tz); out[15] = 1
        return out
    }
}

/// The One Euro filter (Casiez et al., CHI 2012). Time in seconds (monotonic).
final class OneEuroFilter {
    private let minCutoff: Double
    private let beta: Double
    private let dCutoff: Double
    private var x: Double?
    private var dx = 0.0
    private var t = 0.0

    init(minCutoff: Double, beta: Double, dCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.dCutoff = dCutoff
    }

    private func alpha(_ cutoff: Double, _ dt: Double) -> Double {
        let tau = 1.0 / (2.0 * .pi * cutoff)
        return 1.0 / (1.0 + tau / dt)
    }

    func filter(_ value: Double, _ time: Double) -> Double {
        guard let prev = x else {
            x = value; t = time; dx = 0
            return value
        }
        let dt = time - t
        if dt <= 1e-6 { return prev }
        let rawSpeed = (value - prev) / dt
        dx += alpha(dCutoff, dt) * (rawSpeed - dx)
        let cutoff = minCutoff + beta * abs(dx)
        let out = prev + alpha(cutoff, dt) * (value - prev)
        x = out
        t = time
        return out
    }

    func reset() {
        x = nil
        dx = 0
    }
}

struct EuroParams: Equatable {
    var minCutoff: Double
    var beta: Double
}

/// Tracking settings sent from Dart. Every value has a default. The smoothing defaults are UNTUNED.
struct TrackingConfig: Equatable {
    var delegate = "cpu"
    var analysisLongSide = 640
    var minFaceDetectionConfidence: Float = 0.5
    var minFacePresenceConfidence: Float = 0.5
    var minTrackingConfidence: Float = 0.5
    var graceMs: Int64 = 250
    var smoothingEnabled = true
    var dCutoff = 1.0
    var landmarks = EuroParams(minCutoff: 1.0, beta: 8.0)
    var translation = EuroParams(minCutoff: 1.0, beta: 0.05)
    var rotation = EuroParams(minCutoff: 1.0, beta: 3.0)
    var scale = EuroParams(minCutoff: 1.0, beta: 0.01)
    var blendshapes = EuroParams(minCutoff: 2.0, beta: 4.0)

    static func fromMap(_ map: [String: Any]?) -> TrackingConfig {
        var c = TrackingConfig()
        guard let map = map else { return c }
        func num(_ m: [String: Any]?, _ k: String) -> Double? { (m?[k] as? NSNumber)?.doubleValue }
        func euro(_ key: String, _ def: EuroParams) -> EuroParams {
            let m = map[key] as? [String: Any]
            return EuroParams(minCutoff: num(m, "minCutoff") ?? def.minCutoff, beta: num(m, "beta") ?? def.beta)
        }
        func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(hi, max(lo, v)) }
        if let d = (map["delegate"] as? String)?.lowercased(), ["cpu", "gpu", "auto"].contains(d) { c.delegate = d }
        if let v = (map["analysisLongSide"] as? NSNumber)?.intValue { c.analysisLongSide = clamp(v, 240, 1280) }
        if let v = num(map, "minFaceDetectionConfidence") { c.minFaceDetectionConfidence = clamp(Float(v), 0, 1) }
        if let v = num(map, "minFacePresenceConfidence") { c.minFacePresenceConfidence = clamp(Float(v), 0, 1) }
        if let v = num(map, "minTrackingConfidence") { c.minTrackingConfidence = clamp(Float(v), 0, 1) }
        if let v = (map["graceMs"] as? NSNumber)?.int64Value { c.graceMs = clamp(v, 0, 5000) }
        if let v = map["smoothingEnabled"] as? Bool { c.smoothingEnabled = v }
        if let v = num(map, "dCutoff") { c.dCutoff = max(0.01, v) }
        c.landmarks = euro("landmarks", c.landmarks)
        c.translation = euro("translation", c.translation)
        c.rotation = euro("rotation", c.rotation)
        c.scale = euro("scale", c.scale)
        c.blendshapes = euro("blendshapes", c.blendshapes)
        return c
    }
}

/// What MediaPipe reported for one face in one frame.
struct RawFace {
    /// Interleaved x, y, z per landmark; x, y normalised (0..1) in the upright, un-mirrored image.
    var landmarks: [Float]
    var blendshapes: [String: Float]
    /// The matrix as MediaPipe packed it (16 floats), or nil.
    var matrix: [Float]?
}

enum TrackingStatus: String {
    case searching, tracking, held, lost
}

struct TrackingOutput {
    var status: TrackingStatus
    var faceFound: Bool
    var rawLandmarks: [Float]? = nil
    var rawBlendshapes: [String: Float]? = nil
    var rawMatrix: [Float]? = nil
    var rawPose: PoseMath.Pose? = nil
    var smoothedLandmarks: [Float]? = nil
    var smoothedBlendshapes: [String: Float]? = nil
    var smoothedMatrix: [Float]? = nil
    var smoothedPose: PoseMath.Pose? = nil
}

/// Validates, normalises, derives the pose, smooths, and runs the face-lost grace period. Single-threaded use only.
final class TrackingPipeline {
    private let config: TrackingConfig
    private var everFound = false
    private var lastSeenSec = 0.0
    private var lost = false
    private var last: TrackingOutput?
    private(set) var invalidFrames = 0
    private let smoother: PoseSmoother

    init(config: TrackingConfig) {
        self.config = config
        self.smoother = PoseSmoother(config: config)
    }

    func reset() {
        everFound = false
        lost = false
        last = nil
        smoother.reset()
    }

    func process(timeSec: Double, face: RawFace?) -> TrackingOutput {
        var valid: RawFace?
        if let f = face {
            if Self.isValid(f) { valid = f } else { invalidFrames += 1 }
        }
        if let v = valid {
            if !everFound || lost { smoother.reset() }
            everFound = true
            lost = false
            lastSeenSec = timeSec
            let matrix = PoseMath.normalizeMatrix(v.matrix)
            let pose = matrix.map { PoseMath.poseOf($0) }
            let smooth = config.smoothingEnabled ? smoother.smooth(t: timeSec, landmarks: v.landmarks, blendshapes: v.blendshapes, matrix: matrix) : nil
            let smoothedMatrix = smooth?.matrix ?? matrix
            let out = TrackingOutput(
                status: .tracking, faceFound: true,
                rawLandmarks: v.landmarks, rawBlendshapes: v.blendshapes, rawMatrix: matrix, rawPose: pose,
                smoothedLandmarks: smooth?.landmarks ?? v.landmarks,
                smoothedBlendshapes: smooth?.blendshapes ?? v.blendshapes,
                smoothedMatrix: smoothedMatrix,
                smoothedPose: smoothedMatrix.map { PoseMath.poseOf($0) })
            last = out
            return out
        }
        if !everFound { return TrackingOutput(status: .searching, faceFound: false) }
        let held = (timeSec - lastSeenSec) * 1000.0 <= Double(config.graceMs)
        if held && !lost {
            let prev = last
            return TrackingOutput(
                status: .held, faceFound: false,
                smoothedLandmarks: prev?.smoothedLandmarks, smoothedBlendshapes: prev?.smoothedBlendshapes,
                smoothedMatrix: prev?.smoothedMatrix, smoothedPose: prev?.smoothedPose)
        }
        if !lost {
            lost = true
            smoother.reset()
            last = nil
        }
        return TrackingOutput(status: .lost, faceFound: false)
    }

    private static func isValid(_ f: RawFace) -> Bool {
        !f.landmarks.isEmpty && f.landmarks.count % 3 == 0 && f.landmarks.allSatisfy { $0.isFinite }
    }
}

struct Smoothed {
    var landmarks: [Float]
    var blendshapes: [String: Float]
    var matrix: [Float]?
}

final class PoseSmoother {
    private let config: TrackingConfig
    private var landmarkFilters: [OneEuroFilter] = []
    private var blendFilters: [String: OneEuroFilter] = [:]
    private var tx: OneEuroFilter, ty: OneEuroFilter, tz: OneEuroFilter, scale: OneEuroFilter
    private var quat: [OneEuroFilter]
    private var lastQuat: [Double]?

    init(config: TrackingConfig) {
        self.config = config
        func make(_ p: EuroParams) -> OneEuroFilter { OneEuroFilter(minCutoff: p.minCutoff, beta: p.beta, dCutoff: config.dCutoff) }
        tx = make(config.translation); ty = make(config.translation); tz = make(config.translation)
        scale = make(config.scale)
        quat = (0..<4).map { _ in make(config.rotation) }
    }

    private func newFilter(_ p: EuroParams) -> OneEuroFilter { OneEuroFilter(minCutoff: p.minCutoff, beta: p.beta, dCutoff: config.dCutoff) }

    func reset() {
        landmarkFilters = []
        blendFilters.removeAll()
        tx = newFilter(config.translation); ty = newFilter(config.translation); tz = newFilter(config.translation)
        scale = newFilter(config.scale)
        quat = (0..<4).map { _ in newFilter(config.rotation) }
        lastQuat = nil
    }

    func smooth(t: Double, landmarks: [Float], blendshapes: [String: Float], matrix: [Float]?) -> Smoothed {
        if landmarkFilters.count != landmarks.count {
            landmarkFilters = (0..<landmarks.count).map { _ in newFilter(config.landmarks) }
        }
        let lm = (0..<landmarks.count).map { Float(landmarkFilters[$0].filter(Double(landmarks[$0]), t)) }
        var bs: [String: Float] = [:]
        for (name, score) in blendshapes {
            let f = blendFilters[name] ?? newFilter(config.blendshapes)
            blendFilters[name] = f
            bs[name] = min(1, max(0, Float(f.filter(Double(score), t))))
        }
        var outMatrix: [Float]?
        if let m = matrix {
            var q = PoseMath.quaternionOf(m)
            if let prev = lastQuat, (q[0] * prev[0] + q[1] * prev[1] + q[2] * prev[2] + q[3] * prev[3]) < 0 { q = q.map { -$0 } }
            let fq = PoseMath.normalize((0..<4).map { quat[$0].filter(q[$0], t) })
            lastQuat = fq
            let s = scale.filter(PoseMath.poseOf(m).scale, t)
            outMatrix = PoseMath.matrixFrom(
                fq, scale: s, tx: tx.filter(Double(m[12]), t), ty: ty.filter(Double(m[13]), t), tz: tz.filter(Double(m[14]), t))
        }
        return Smoothed(landmarks: lm, blendshapes: bs, matrix: outMatrix)
    }
}

/// Camera facts about the analysed image.
struct FrameInfo {
    var timestampMs: Int64
    var width: Int
    var height: Int
    var rotationDegrees: Int
    var mirrored: Bool
    var facing: String
}

struct FrameStats {
    var cameraFps: Double
    var trackerFps: Double
    var inferenceMs: Double
    var droppedFrames: Int64
    var invalidFrames: Int
}

/// Event dictionaries. Keys are the contract with the Dart parser (schema 1); `[Float]` is passed as-is and the plugin wraps
/// it in `FlutterStandardTypedData(float32:)` when sending (see `FaceTrackingPlugin.encode`).
enum TrackingEvents {
    static let schemaVersion = 1

    static func frame(info: FrameInfo, out: TrackingOutput, stats: FrameStats, delegate: String) -> [String: Any?] {
        [
            "type": "frame",
            "schema": schemaVersion,
            "timestampMs": info.timestampMs,
            "frameWidth": info.width,
            "frameHeight": info.height,
            "rotationDegrees": info.rotationDegrees,
            "mirrored": info.mirrored,
            "facing": info.facing,
            "status": out.status.rawValue,
            "faceFound": out.faceFound,
            "confidence": nil,  // The Face Landmarker result carries no per-face confidence: stays null, never invented.
            "delegate": delegate,
            "raw": channel(out.rawLandmarks, out.rawBlendshapes, out.rawMatrix, out.rawPose),
            "smoothed": channel(out.smoothedLandmarks, out.smoothedBlendshapes, out.smoothedMatrix, out.smoothedPose),
            "stats": [
                "cameraFps": stats.cameraFps, "trackerFps": stats.trackerFps, "inferenceMs": stats.inferenceMs,
                "droppedFrames": stats.droppedFrames, "invalidFrames": stats.invalidFrames,
            ] as [String: Any],
        ]
    }

    private static func channel(_ landmarks: [Float]?, _ blend: [String: Float]?, _ matrix: [Float]?, _ pose: PoseMath.Pose?) -> [String: Any?]? {
        if landmarks == nil && blend == nil && matrix == nil && pose == nil { return nil }
        return [
            "landmarks": landmarks,
            "blendshapes": blend,
            "matrix": matrix,
            "pose": pose.map {
                ["yaw": $0.yaw, "pitch": $0.pitch, "roll": $0.roll, "scale": $0.scale, "tx": $0.tx, "ty": $0.ty, "tz": $0.tz] as [String: Any]
            },
        ]
    }

    static func ready(delegate: String, requested: String, fellBack: Bool) -> [String: Any?] {
        ["type": "ready", "schema": schemaVersion, "delegate": delegate, "requestedDelegate": requested, "delegateFellBack": fellBack]
    }

    static func error(code: String, fatal: Bool) -> [String: Any?] {
        ["type": "error", "code": code, "fatal": fatal]
    }
}
