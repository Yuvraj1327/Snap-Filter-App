import AVFoundation
import CoreMedia
import Foundation
import UIKit
#if canImport(MediaPipeTasksVision)
import MediaPipeTasksVision
#endif

// STATUS: written, NOT compiled. This development machine has no Xcode / iOS SDK (see docs/MEDIAPIPE_FACE_TRACKING.md, "iOS").
// What WAS checked: every MediaPipe call below was compared with the real headers of the CocoaPods pod
// `MediaPipeTasksVision` 1.0.1 (Objective-C API: MPPFaceLandmarker, MPPImage, MPPBaseOptions, ...), downloaded and read.
// The pure-Swift logic it relies on (TrackingMath.swift) IS compiled and tested on the host (ios/CustomArTests).
//
// One session owns the camera AND the tracker (same design as Android): frames never cross into Dart, only results do.

/// Why a session could not start. `rawValue` is the error code sent to Dart.
enum TrackingStartError: String, Error {
    case noCamera = "no_camera"
    case cameraFailed = "camera_failed"
    case modelFailed = "model_failed"
    case unsupported = "unsupported_ios"
}

#if canImport(MediaPipeTasksVision)

/// Wraps MediaPipe's FaceLandmarker in live-stream mode (one face, landmarks + blendshapes + facial transformation matrix).
final class MediaPipeFaceEngine: NSObject, FaceLandmarkerLiveStreamDelegate {
    private var landmarker: FaceLandmarker?
    private let onResult: (RawFace?, Int64) -> Void
    private let onError: (String) -> Void
    /// The delegate that is actually running (`cpu` or `gpu`).
    private(set) var delegateInUse = "cpu"
    private(set) var delegateFellBack = false

    init(modelPath: String, config: TrackingConfig, onResult: @escaping (RawFace?, Int64) -> Void, onError: @escaping (String) -> Void) throws {
        self.onResult = onResult
        self.onError = onError
        super.init()
        let wantGpu = config.delegate == "gpu" || config.delegate == "auto"
        if wantGpu {
            do {
                landmarker = try makeLandmarker(modelPath, config, gpu: true)
                delegateInUse = "gpu"
            } catch {
                landmarker = nil
                delegateFellBack = true // GPU could not be created: fall back to CPU instead of failing
            }
        }
        if landmarker == nil { landmarker = try makeLandmarker(modelPath, config, gpu: false) }
    }

    private func makeLandmarker(_ path: String, _ config: TrackingConfig, gpu: Bool) throws -> FaceLandmarker {
        let options = FaceLandmarkerOptions()
        options.baseOptions.modelAssetPath = path
        options.baseOptions.delegate = gpu ? .GPU : .CPU
        options.runningMode = .liveStream
        options.numFaces = 1
        options.minFaceDetectionConfidence = config.minFaceDetectionConfidence
        options.minFacePresenceConfidence = config.minFacePresenceConfidence
        options.minTrackingConfidence = config.minTrackingConfidence
        options.outputFaceBlendshapes = true
        options.outputFacialTransformationMatrixes = true
        options.faceLandmarkerLiveStreamDelegate = self
        return try FaceLandmarker(options: options)
    }

    /// Submits one frame. The sample buffer must already be upright (the capture connection rotates it).
    func detect(_ sampleBuffer: CMSampleBuffer, timestampMs: Int64) throws {
        guard let landmarker = landmarker else { return }
        let image = try MPImage(sampleBuffer: sampleBuffer, orientation: .up)
        try landmarker.detectAsync(image: image, timestampInMilliseconds: Int(timestampMs))
    }

    func close() {
        landmarker = nil // FaceLandmarker releases the task graph on deinit
    }

    // FaceLandmarkerLiveStreamDelegate (called on a MediaPipe queue)
    func faceLandmarker(_ faceLandmarker: FaceLandmarker, didFinishDetection result: FaceLandmarkerResult?, timestampInMilliseconds: Int, error: Error?) {
        if error != nil {
            onError("tracker_error")
            return
        }
        guard let result = result, let first = result.faceLandmarks.first, !first.isEmpty else {
            onResult(nil, Int64(timestampInMilliseconds))
            return
        }
        var lm = [Float]()
        lm.reserveCapacity(first.count * 3)
        for p in first { lm.append(p.x); lm.append(p.y); lm.append(p.z) }
        var blend = [String: Float]()
        if let cats = result.faceBlendshapes.first?.categories {
            for c in cats { if let name = c.categoryName { blend[name] = c.score } }
        }
        var matrix: [Float]?
        if let m = result.facialTransformationMatrixes.first, m.rows * m.columns == 16 {
            // Raw buffer, layout auto-detected by PoseMath.normalizeMatrix (same as Android).
            matrix = Array(UnsafeBufferPointer(start: m.data, count: 16))
        }
        onResult(RawFace(landmarks: lm, blendshapes: blend, matrix: matrix), Int64(timestampInMilliseconds))
    }
}

#endif

/// Camera + tracker for one tracking session. Created, started and shut down by `FaceTrackingPlugin`.
final class FaceTrackingSession: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let captureSession = AVCaptureSession()
    private let config: TrackingConfig
    private let modelPath: String
    private let emit: ([String: Any?]) -> Void

    private let sessionQueue = DispatchQueue(label: "com.newlooks.hairbeard.customar.session")
    private let videoQueue = DispatchQueue(label: "com.newlooks.hairbeard.customar.video")
    private let resultQueue = DispatchQueue(label: "com.newlooks.hairbeard.customar.result")

    private let pipeline: TrackingPipeline
    private var facingFront = true
    private var running = false
    private var observers: [NSObjectProtocol] = []

    // Frame bookkeeping (videoQueue)
    private var lastSubmittedMs: Int64 = -1
    private var inFlight = false
    private var inFlightSince = Date.distantPast
    private var droppedFrames: Int64 = 0 // guarded by stateLock

    // State shared by the camera queue and the result queue; always touched under `stateLock`.
    private let stateLock = NSLock()
    private var submitted: [Int64: (at: Date, info: FrameInfo)] = [:]
    private var cameraWindow = RateWindow()
    private var trackerWindow = RateWindow()
    private var inferenceMs = 0.0
    private var delegateInUse = "cpu"

    // Coalesced posting to the main queue (latest wins)
    private let pendingLock = NSLock()
    private var pending: [String: Any?]?

    #if canImport(MediaPipeTasksVision)
    private var engine: MediaPipeFaceEngine?
    #endif

    init(modelPath: String, config: TrackingConfig, emit: @escaping ([String: Any?]) -> Void) {
        self.modelPath = modelPath
        self.config = config
        self.emit = emit
        self.pipeline = TrackingPipeline(config: config)
        super.init()
    }

    static func hasCamera(front: Bool) -> Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back) != nil
    }

    /// Loads the model, configures the camera and starts it. `done` gets nil on success or the error code. Any thread.
    func start(front: Bool, done: @escaping (TrackingStartError?) -> Void) {
        sessionQueue.async { [self] in
            #if canImport(MediaPipeTasksVision)
            facingFront = front
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back) else {
                done(.noCamera); return
            }
            do {
                engine = try MediaPipeFaceEngine(
                    modelPath: modelPath, config: config,
                    onResult: { [weak self] face, ts in self?.handleResult(face, timestampMs: ts) },
                    onError: { [weak self] code in self?.emit(TrackingEvents.error(code: code, fatal: true)) })
            } catch {
                done(.modelFailed); return
            }
            do {
                try configureCamera(device)
            } catch {
                engine?.close(); engine = nil
                done(.cameraFailed); return
            }
            running = true
            registerObservers()
            captureSession.startRunning()
            if let engine = engine {
                stateLock.lock(); delegateInUse = engine.delegateInUse; stateLock.unlock()
                emit(TrackingEvents.ready(delegate: engine.delegateInUse, requested: config.delegate, fellBack: engine.delegateFellBack))
            }
            done(nil)
            #else
            // The MediaPipe pod is not linked into this build: report it precisely instead of faking results.
            done(.unsupported)
            #endif
        }
    }

    private func configureCamera(_ device: AVCaptureDevice) throws {
        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }
        captureSession.sessionPreset = config.analysisLongSide > 640 ? .hd1280x720 : .vga640x480
        let input = try AVCaptureDeviceInput(device: device)
        guard captureSession.canAddInput(input) else { throw TrackingStartError.cameraFailed }
        captureSession.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard captureSession.canAddOutput(output) else { throw TrackingStartError.cameraFailed }
        captureSession.addOutput(output)

        // Deliver UPRIGHT, UN-mirrored buffers (the same contract as Android): portrait only for this phase. The preview
        // layer mirrors the front camera by itself; `mirrored` in the events tells consumers to do the same.
        if let connection = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
        }
    }

    private func registerObservers() {
        let center = NotificationCenter.default
        // Release the camera in the background and take it again on return (AVFoundation would interrupt it anyway).
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self = self else { return }
            self.sessionQueue.async { if self.captureSession.isRunning { self.captureSession.stopRunning() } }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self = self else { return }
            self.sessionQueue.async { if self.running && !self.captureSession.isRunning { self.captureSession.startRunning() } }
        })
    }

    /// Stops the camera, the tracker and every observer. Safe to call more than once.
    func shutdown() {
        sessionQueue.sync {
            running = false
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers.removeAll()
            if captureSession.isRunning { captureSession.stopRunning() }
            captureSession.beginConfiguration()
            captureSession.inputs.forEach { captureSession.removeInput($0) }
            captureSession.outputs.forEach { captureSession.removeOutput($0) }
            captureSession.commitConfiguration()
            #if canImport(MediaPipeTasksVision)
            engine?.close()
            engine = nil
            #endif
        }
    }

    // MARK: Frames (videoQueue)

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        #if canImport(MediaPipeTasksVision)
        guard running, let engine = engine, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        stateLock.lock(); cameraWindow.tick(); stateLock.unlock()
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        var ms = Int64(CMTimeGetSeconds(pts) * 1000)
        // Heal a stuck "in flight" flag (a result that never came back) after one second.
        if inFlight && Date().timeIntervalSince(inFlightSince) > 1 { inFlight = false }
        if inFlight { stateLock.lock(); droppedFrames += 1; stateLock.unlock(); return }
        if ms <= lastSubmittedMs { ms = lastSubmittedMs + 1 } // MediaPipe needs strictly increasing timestamps
        lastSubmittedMs = ms
        let info = FrameInfo(
            timestampMs: ms, width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels),
            rotationDegrees: 0, mirrored: facingFront, facing: facingFront ? "front" : "back")
        inFlight = true
        inFlightSince = Date()
        stateLock.lock(); submitted[ms] = (Date(), info); stateLock.unlock()
        do {
            try engine.detect(sampleBuffer, timestampMs: ms)
        } catch {
            inFlight = false
            stateLock.lock(); submitted.removeValue(forKey: ms); stateLock.unlock()
            emit(TrackingEvents.error(code: "detect_failed", fatal: false))
        }
        #endif
    }

    // MARK: Results (MediaPipe queue -> resultQueue)

    private func handleResult(_ face: RawFace?, timestampMs: Int64) {
        resultQueue.async { [self] in
            // Free the camera queue for the next frame as soon as this result is in.
            videoQueue.async { self.inFlight = false }
            stateLock.lock()
            let entry = submitted.removeValue(forKey: timestampMs)
            if let entry = entry {
                let ms = Date().timeIntervalSince(entry.at) * 1000
                inferenceMs = inferenceMs == 0 ? ms : inferenceMs * 0.9 + ms * 0.1
            }
            // Results of frames submitted long ago and never answered must not accumulate.
            if submitted.count > 8 { submitted = submitted.filter { $0.key >= timestampMs } }
            trackerWindow.tick()
            let camFps = cameraWindow.rate, trkFps = trackerWindow.rate, inference = inferenceMs, dropped = droppedFrames
            let delegate = delegateInUse
            stateLock.unlock()
            guard let info = entry?.info else { return } // a late result of a frame we already gave up on
            let out = pipeline.process(timeSec: Double(timestampMs) / 1000, face: face)
            let stats = FrameStats(
                cameraFps: camFps, trackerFps: trkFps, inferenceMs: inference, droppedFrames: dropped, invalidFrames: pipeline.invalidFrames)
            postLatest(TrackingEvents.frame(info: info, out: out, stats: stats, delegate: delegate))
        }
    }

    /// Only the newest event is delivered if the main queue is behind.
    private func postLatest(_ event: [String: Any?]) {
        pendingLock.lock()
        let wasEmpty = pending == nil
        pending = event
        pendingLock.unlock()
        guard wasEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.pendingLock.lock()
            let e = self.pending
            self.pending = nil
            self.pendingLock.unlock()
            if let e = e { self.emit(e) }
        }
    }
}

/// Events per second over a sliding one-second window.
struct RateWindow {
    private var stamps: [TimeInterval] = []
    private(set) var rate: Double = 0

    mutating func tick() {
        let now = Date().timeIntervalSince1970
        stamps.append(now)
        stamps.removeAll { now - $0 > 1.0 }
        rate = Double(stamps.count)
    }
}
