import Foundation

// Standalone tests for ios/Runner/CustomAr/TrackingMath.swift (the pure-Swift half of the iOS face tracking).
// Mirrors the Kotlin PoseMathTest / TrackingPipelineTest so both platforms are held to the same behaviour.
// Not part of the Xcode project: it needs no simulator and no Xcode, only a Swift toolchain. Run: ./run_tests.sh

var failures = 0
var checks = 0
var currentTest = ""

func test(_ name: String, _ body: () -> Void) {
    currentTest = name
    let before = failures
    body()
    print((failures == before ? "PASS " : "FAIL ") + name)
}

func check(_ cond: Bool, _ msg: @autoclosure () -> String = "", line: Int = #line) {
    checks += 1
    if !cond { failures += 1; print("  ✗ [\(currentTest)] line \(line) \(msg())") }
}

func near(_ a: Double, _ b: Double, _ tol: Double = 1e-3, line: Int = #line) {
    check(abs(a - b) <= tol, "expected \(a) ≈ \(b) (±\(tol))", line: line)
}

/// Deterministic pseudo-random (so the jitter test is repeatable).
struct LCG {
    var s: UInt64
    mutating func next() -> Float {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Float((s >> 33) % 100_000) / 100_000
    }
}

let n = 478
func face(dx: Float = 0, matrix: [Float]? = PoseMath.matrixOf(yawDeg: 0, pitchDeg: 0, rollDeg: 0, scale: 1, tx: 0, ty: 0, tz: -50),
          noise: Float = 0, rnd: inout LCG) -> RawFace {
    var lm = [Float](repeating: 0, count: n * 3)
    for i in 0..<lm.count { lm[i] = 0.5 + dx + (i % 3 == 2 ? 0 : (rnd.next() - 0.5) * noise) }
    return RawFace(landmarks: lm, blendshapes: ["jawOpen": 0.2, "mouthSmileLeft": 0.1], matrix: matrix)
}
var g = LCG(s: 1)
func f(_ dx: Float = 0, matrix: [Float]? = PoseMath.matrixOf(yawDeg: 0, pitchDeg: 0, rollDeg: 0, scale: 1, tx: 0, ty: 0, tz: -50)) -> RawFace {
    face(dx: dx, matrix: matrix, rnd: &g)
}

// MARK: PoseMath

test("identity matrix has zero angles") {
    let m = PoseMath.matrixOf(yawDeg: 0, pitchDeg: 0, rollDeg: 0, scale: 1, tx: 0, ty: 0, tz: -50)
    let p = PoseMath.poseOf(PoseMath.normalizeMatrix(m)!)
    near(0, p.yaw); near(0, p.pitch); near(0, p.roll); near(1, p.scale); near(-50, p.tz)
}

test("angles round-trip for combined rotations") {
    for yaw in [-60.0, -20, 0, 15, 55] { for pitch in [-35.0, 0, 25] { for roll in [-30.0, 0, 40] {
        let m = PoseMath.matrixOf(yawDeg: yaw, pitchDeg: pitch, rollDeg: roll, scale: 1.2, tx: 3, ty: -4, tz: -45)
        let p = PoseMath.poseOf(PoseMath.normalizeMatrix(m)!)
        near(yaw, p.yaw, 1e-2); near(pitch, p.pitch, 1e-2); near(roll, p.roll, 1e-2)
        near(1.2, p.scale); near(3, p.tx); near(-4, p.ty); near(-45, p.tz)
    } } }
}

test("nose towards image right is positive yaw; looking up is positive pitch") {
    let m = PoseMath.matrixOf(yawDeg: 30, pitchDeg: 0, rollDeg: 0, scale: 1, tx: 0, ty: 0, tz: -40)
    check(m[8] > 0); check(PoseMath.poseOf(m).yaw > 29)
    let u = PoseMath.matrixOf(yawDeg: 0, pitchDeg: 20, rollDeg: 0, scale: 1, tx: 0, ty: 0, tz: -40)
    check(u[9] > 0); near(20, PoseMath.poseOf(u).pitch, 1e-2)
}

test("row-major input is detected and transposed") {
    let col = PoseMath.matrixOf(yawDeg: 25, pitchDeg: -10, rollDeg: 15, scale: 1, tx: 2, ty: 3, tz: -60)
    let row = (0..<16).map { i in col[(i % 4) * 4 + i / 4] }
    let nrm = PoseMath.normalizeMatrix(row)
    check(nrm != nil)
    if let nrm = nrm { for i in 0..<16 { check(abs(nrm[i] - col[i]) < 1e-6) } }
}

test("invalid matrices are rejected") {
    check(PoseMath.normalizeMatrix(nil) == nil)
    check(PoseMath.normalizeMatrix([Float](repeating: 0, count: 15)) == nil)
    check(PoseMath.normalizeMatrix([Float](repeating: .nan, count: 16)) == nil)
    check(PoseMath.normalizeMatrix([Float](repeating: 1, count: 16)) == nil)
    var zeroScale = [Float](repeating: 0, count: 16); zeroScale[15] = 1
    check(PoseMath.normalizeMatrix(zeroScale) == nil)
}

test("quaternion round trip preserves the rotation") {
    let m = PoseMath.matrixOf(yawDeg: 40, pitchDeg: 15, rollDeg: -25, scale: 0.9, tx: 1, ty: 2, tz: -55)
    let back = PoseMath.matrixFrom(PoseMath.quaternionOf(m), scale: 0.9, tx: 1, ty: 2, tz: -55)
    for i in 0..<16 { check(abs(m[i] - back[i]) < 1e-4) }
}

// MARK: One Euro filter

test("one euro: first value passes through, a still signal stays, same instant returns previous") {
    let e = OneEuroFilter(minCutoff: 1, beta: 0)
    near(5, e.filter(5, 0)); near(5, e.filter(5, 0.033)); near(5, e.filter(9, 0.033))
}

// MARK: TrackingPipeline

test("no face before any face is searching") {
    let p = TrackingPipeline(config: TrackingConfig())
    let out = p.process(timeSec: 0, face: nil)
    check(out.status == .searching); check(!out.faceFound)
    check(out.rawLandmarks == nil && out.smoothedLandmarks == nil)
}

test("raw stays separate from smoothed") {
    let p = TrackingPipeline(config: TrackingConfig())
    _ = p.process(timeSec: 0, face: f(0))
    let out = p.process(timeSec: 0.033, face: f(0.05))
    check(out.status == .tracking && out.faceFound)
    check(abs(out.rawLandmarks![0] - 0.55) < 1e-6)
    check(out.smoothedLandmarks![0] < 0.55)
    check(out.rawPose != nil && out.smoothedPose != nil)
}

test("smoothing reduces jitter on a still face") {
    let p = TrackingPipeline(config: TrackingConfig())
    var r = LCG(s: 7)
    var raw: [Double] = [], sm: [Double] = []
    for i in 0..<90 {
        let out = p.process(timeSec: Double(i) / 30, face: face(noise: 0.01, rnd: &r))
        if i >= 15 { raw.append(Double(out.rawLandmarks![0])); sm.append(Double(out.smoothedLandmarks![0])) }
    }
    func sd(_ v: [Double]) -> Double { let m = v.reduce(0, +) / Double(v.count); return (v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count)).squareRoot() }
    check(sd(sm) < sd(raw) * 0.6, "smoothed \(sd(sm)) vs raw \(sd(raw))")
}

test("smoothing follows fast movement with bounded lag") {
    let p = TrackingPipeline(config: TrackingConfig())
    var out: TrackingOutput?
    for i in 0..<30 { out = p.process(timeSec: Double(i) / 30, face: f(Float(i) * 0.01)) }
    check(abs(out!.rawLandmarks![0] - out!.smoothedLandmarks![0]) < 0.08)
}

test("smoothing can be disabled so smoothed equals raw") {
    var c = TrackingConfig(); c.smoothingEnabled = false
    let p = TrackingPipeline(config: c)
    _ = p.process(timeSec: 0, face: f(0))
    let out = p.process(timeSec: 0.033, face: f(0.05))
    check(out.rawLandmarks![0] == out.smoothedLandmarks![0])
}

test("face loss holds during grace, then lost and reset, without flapping") {
    var c = TrackingConfig(); c.graceMs = 250
    let p = TrackingPipeline(config: c)
    let seen = p.process(timeSec: 1.0, face: f(0))
    let held = p.process(timeSec: 1.1, face: nil)
    check(held.status == .held && !held.faceFound)
    check(held.rawLandmarks == nil)
    check(held.smoothedLandmarks! == seen.smoothedLandmarks!)
    let lost = p.process(timeSec: 1.4, face: nil)
    check(lost.status == .lost); check(lost.smoothedLandmarks == nil && lost.smoothedPose == nil)
    check(p.process(timeSec: 2.0, face: nil).status == .lost)
}

test("a returning face starts fresh without gliding from the old position") {
    var c = TrackingConfig(); c.graceMs = 100
    let p = TrackingPipeline(config: c)
    _ = p.process(timeSec: 0, face: f(0)); _ = p.process(timeSec: 0.033, face: f(0))
    _ = p.process(timeSec: 1.0, face: nil); _ = p.process(timeSec: 2.0, face: nil)
    let back = p.process(timeSec: 2.1, face: f(0.3))
    check(back.status == .tracking)
    check(abs(back.rawLandmarks![0] - back.smoothedLandmarks![0]) < 1e-6)
}

test("non-finite landmarks are counted and treated as no face") {
    let p = TrackingPipeline(config: TrackingConfig())
    let bad = RawFace(landmarks: [Float](repeating: .nan, count: n * 3), blendshapes: [:], matrix: nil)
    check(p.process(timeSec: 0, face: bad).status == .searching); check(p.invalidFrames == 1)
    _ = p.process(timeSec: 0.033, face: f(0))
    check(p.process(timeSec: 0.066, face: bad).status == .held); check(p.invalidFrames == 2)
}

test("an invalid matrix keeps landmarks but has no pose") {
    let p = TrackingPipeline(config: TrackingConfig())
    let out = p.process(timeSec: 0, face: f(0, matrix: [Float](repeating: .nan, count: 16)))
    check(out.status == .tracking); check(out.rawLandmarks != nil)
    check(out.rawMatrix == nil && out.rawPose == nil && out.smoothedPose == nil)
}

test("smoothed rotation never flips at the quaternion sign boundary") {
    let p = TrackingPipeline(config: TrackingConfig())
    var last = 0.0
    for i in 0..<40 {
        let yaw = 170 + Double(i) * 0.5
        let out = p.process(timeSec: Double(i) / 30, face: f(0, matrix: PoseMath.matrixOf(yawDeg: yaw, pitchDeg: 0, rollDeg: 0, scale: 1, tx: 0, ty: 0, tz: -50)))
        let y = out.smoothedPose!.yaw
        if i > 0 { check(abs((y - last + 540).truncatingRemainder(dividingBy: 360) - 180) < 20, "jump at \(i): \(last) -> \(y)") }
        last = y
    }
}

test("config parsing uses defaults and clamps bad values") {
    let d = TrackingConfig.fromMap(nil)
    check(d.delegate == "cpu")
    let c = TrackingConfig.fromMap(["delegate": "GPU", "analysisLongSide": 99999, "graceMs": -5, "landmarks": ["beta": 3.5], "x": 1])
    check(c.delegate == "gpu"); check(c.analysisLongSide == 1280); check(c.graceMs == 0)
    near(3.5, c.landmarks.beta, 0); near(d.landmarks.minCutoff, c.landmarks.minCutoff, 0)
    check(TrackingConfig.fromMap(["delegate": "tpu"]).delegate == "cpu")
    // Same defaults as Dart/Kotlin.
    check(d.graceMs == 250 && d.analysisLongSide == 640 && d.smoothingEnabled)
    near(8.0, d.landmarks.beta, 0); near(0.05, d.translation.beta, 0); near(3.0, d.rotation.beta, 0)
}

test("frame event carries the documented keys") {
    let p = TrackingPipeline(config: TrackingConfig())
    let out = p.process(timeSec: 0, face: f())
    let info = FrameInfo(timestampMs: 1234, width: 480, height: 640, rotationDegrees: 270, mirrored: true, facing: "front")
    let e = TrackingEvents.frame(info: info, out: out, stats: FrameStats(cameraFps: 30, trackerFps: 29, inferenceMs: 12.5, droppedFrames: 2, invalidFrames: 0), delegate: "cpu")
    for k in ["type", "schema", "timestampMs", "frameWidth", "frameHeight", "rotationDegrees", "mirrored", "facing", "status", "faceFound", "confidence", "delegate", "raw", "smoothed", "stats"] {
        check(e.keys.contains(k), "missing \(k)")
    }
    check(e["type"] as? String == "frame"); check(e["mirrored"] as? Bool == true)
    check((e["confidence"] ?? nil) == nil)
    let searching = TrackingEvents.frame(info: info, out: TrackingPipeline(config: TrackingConfig()).process(timeSec: 0, face: nil),
                                         stats: FrameStats(cameraFps: 0, trackerFps: 0, inferenceMs: 0, droppedFrames: 0, invalidFrames: 0), delegate: "cpu")
    check((searching["raw"] ?? nil) == nil); check(searching["status"] as? String == "searching")
    check(TrackingEvents.error(code: "x", fatal: true)["fatal"] as? Bool == true)
    check(TrackingEvents.ready(delegate: "gpu", requested: "gpu", fellBack: false)["delegate"] as? String == "gpu")
}

print("\n\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
