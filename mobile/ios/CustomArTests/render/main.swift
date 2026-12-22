import Foundation

// Standalone tests for ios/Runner/CustomAr/Render/RenderCore.swift (the pure-Swift half of the iOS 3D renderer).
// Mirrors the Kotlin RenderMathTest / GlbValidatorTest / ModelSourcesTest / RenderStatsTest. Run: ./run_tests.sh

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

func near(_ a: Float, _ b: Float, _ tol: Float = 1e-6, line: Int = #line) { check(abs(a - b) <= tol, "expected \(a) ≈ \(b)", line: line) }

func scaleMatrix(_ s: Float) -> [Float] { var m = ArRenderMath.identity; m[0] = s; m[5] = s; m[10] = s; return m }

test("identity is valid, multiply by identity is a no-op") {
    let t = ArRenderMath.translation(1, 2, -3)
    check(ArRenderMath.multiply(ArRenderMath.identity, t) == t)
    check(ArRenderMath.multiply(t, ArRenderMath.identity) == t)
    check(ArRenderMath.validated(t) != nil)
}

test("multiply applies the right operand first") {
    let m = ArRenderMath.multiply(ArRenderMath.translation(1, 0, 0), scaleMatrix(2))
    near(m[0] * 1 + m[12], 3)
}

test("rejects non-finite, wrong size and perspective matrices") {
    check(ArRenderMath.validated(nil) == nil)
    check(ArRenderMath.validated([Float](repeating: 0, count: 15)) == nil)
    var nan = ArRenderMath.identity; nan[12] = .nan
    check(ArRenderMath.validated(nan) == nil)
    var inf = ArRenderMath.identity; inf[5] = .infinity
    check(ArRenderMath.validated(inf) == nil)
    var persp = ArRenderMath.identity; persp[3] = 0.5
    check(ArRenderMath.validated(persp) == nil)
    var w = ArRenderMath.identity; w[15] = 2
    check(ArRenderMath.validated(w) == nil)
}

test("rejects collapsed and exploding scale, accepts a normal one") {
    check(ArRenderMath.validated(scaleMatrix(0)) == nil)
    check(ArRenderMath.validated(scaleMatrix(1e-6)) == nil)
    check(ArRenderMath.validated(scaleMatrix(1e6)) == nil)
    check(ArRenderMath.validated(scaleMatrix(0.5)) != nil)
}

test("face pose centimetres become metres keeping rotation and scale") {
    var m = ArRenderMath.identity
    m[0] = 0; m[2] = -1.1; m[5] = 1.1; m[8] = 1.1; m[10] = 0
    m[12] = 10; m[13] = 20; m[14] = -50
    let out = ArRenderMath.facePoseCmToMetres(m)!
    near(out[12], 0.10); near(out[13], 0.20); near(out[14], -0.50)
    for i in [0, 1, 2, 4, 5, 6, 8, 9, 10] { near(out[i], m[i], 0) }
    near(m[12], 10, 0)
    check(ArRenderMath.facePoseCmToMetres(nil) == nil)
    check(ArRenderMath.facePoseCmToMetres([Float](repeating: 0, count: 16)) == nil)
}

test("floats(from:) accepts the codec containers") {
    check(ArRenderMath.floats(from: [1.0, 2.0] as [Double]) == [1, 2])
    check(ArRenderMath.floats(from: [1, 2] as [Float]) == [1, 2])
    check(ArRenderMath.floats(from: [NSNumber(value: 1), NSNumber(value: 2.5)]) == [1, 2.5])
    check(ArRenderMath.floats(from: "x") == nil)
    check(ArRenderMath.floats(from: nil) == nil)
}

func glb(magic: UInt32 = 0x46546C67, version: UInt32 = 2, length: UInt32? = nil, chunk: UInt32 = 4, type: UInt32 = 0x4E4F534A, extra: Int = 0) -> Data {
    var d = Data()
    func put(_ v: UInt32) { var le = v.littleEndian; withUnsafeBytes(of: &le) { d.append(contentsOf: $0) } }
    let total = 20 + Int(chunk) + extra
    put(magic); put(version); put(length ?? UInt32(total)); put(chunk); put(type)
    d.append(Data(count: Int(chunk) + extra))
    return d
}

test("GLB validator accepts a well-formed header and trailing padding") {
    let r = GlbValidator.validate(glb())
    check(r.ok); check(r.declaredLength == 24)
    check(GlbValidator.validate(glb(length: 24, extra: 8)).ok)
}

test("GLB validator rejects empty, tiny, other formats, bad version, truncation, missing JSON chunk") {
    check(GlbValidator.validate(Data()).problem == .tooSmall)
    check(GlbValidator.validate(Data(count: 19)).problem == .tooSmall)
    check(GlbValidator.validate(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [UInt8](repeating: 0, count: 40))).problem == .badMagic)
    check(GlbValidator.validate(glb(version: 1)).problem == .badVersion)
    check(GlbValidator.validate(glb(length: 500)).problem == .lengthMismatch)
    check(GlbValidator.validate(glb(chunk: 1000).prefix(40)).problem == .lengthMismatch)
    check(GlbValidator.validate(glb(type: 0x004E4942)).problem == .noJsonChunk)
    check(GlbValidator.Problem.badMagic.code == "model_invalid")
    check(GlbValidator.Problem.tooLarge.code == "model_too_large")
}

test("the ten bundled models are structurally valid; a truncated one is rejected") {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../assets/models/3d").standardized
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path).filter({ $0.hasSuffix(".glb") }).sorted() else {
        print("  (assets/models/3d not found: skipped)"); return
    }
    check(names.count == 10, "found \(names.count)")
    for n in names {
        let data = try! Data(contentsOf: dir.appendingPathComponent(n))
        let r = GlbValidator.validate(data)
        check(r.ok, "\(n): \(String(describing: r.problem))")
        check(r.declaredLength == data.count, "\(n) length")
    }
    if let first = names.first {
        let data = try! Data(contentsOf: dir.appendingPathComponent(first))
        check(!GlbValidator.validate(data.prefix(data.count / 2)).ok)
    }
}

test("model sources: only model asset keys, only .glb files inside the app's storage") {
    check(ArModelSources.isSafeAssetKey("assets/models/3d/classic_short.glb"))
    check(ArModelSources.isSafeAssetKey("assets/models/x/y.GLTF"))
    for bad in [nil, "", "assets/models/face_landmarker.task", "assets/env/.env", "assets/models/../env/a.glb", "assets/models/a\\b.glb", "/etc/passwd.glb"] as [String?] {
        check(!ArModelSources.isSafeAssetKey(bad), "\(String(describing: bad))")
    }
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("armodel-\(UUID().uuidString)")
    let files = base.appendingPathComponent("files"), evil = base.appendingPathComponent("files-evil")
    try! FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
    try! FileManager.default.createDirectory(at: evil, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    let inside = files.appendingPathComponent("m.glb"), outside = evil.appendingPathComponent("m.glb"), wrongExt = files.appendingPathComponent("m.txt")
    for f in [inside, outside, wrongExt] { try! Data("x".utf8).write(to: f) }
    check(ArModelSources.isFileAllowed(inside.path, allowedDirs: [files]))
    check(!ArModelSources.isFileAllowed(outside.path, allowedDirs: [files]), "sibling prefix trick")
    check(!ArModelSources.isFileAllowed(wrongExt.path, allowedDirs: [files]))
    check(!ArModelSources.isFileAllowed(files.appendingPathComponent("../files-evil/m.glb").path, allowedDirs: [files]))
    check(!ArModelSources.isFileAllowed(nil, allowedDirs: [files]))
    check(!ArModelSources.isFileAllowed("", allowedDirs: [files]))
}

test("render stats: fps and frame time once per window; skipped frames counted but not averaged") {
    var s = ArRenderStats(windowNs: 1_000_000_000)
    var snap: ArRenderStats.Snapshot?
    for i in 0...60 { if let r = s.frame(nowNs: Int64(i) * 16_666_667, cpuMs: 4, rendered: true) { snap = r } }
    check(snap != nil)
    check(abs(snap!.fps - 60) < 1.5, "fps \(snap!.fps)")
    check(snap!.avgFrameMs == 4 && snap!.maxFrameMs == 4)
    var t = ArRenderStats(windowNs: 100)
    check(t.frame(nowNs: 0, cpuMs: 2, rendered: true) == nil)
    check(t.frame(nowNs: 50, cpuMs: 99, rendered: false) == nil)
    let w = t.frame(nowNs: 120, cpuMs: 4, rendered: true)!
    check(w.frames == 2 && w.skipped == 1 && w.avgFrameMs == 3 && w.totalFrames == 2)
    t.reset()
    check(t.frame(nowNs: 1000, cpuMs: 1, rendered: true) == nil)
}

test("load tracker is latest-wins") {
    let t = ArLoadTracker()
    let a = t.next()
    check(t.isCurrent(a))
    let b = t.next()
    check(!t.isCurrent(a) && t.isCurrent(b))
    t.cancelAll()
    check(!t.isCurrent(b))
}

print("\n\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
