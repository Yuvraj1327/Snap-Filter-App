# On-device face tracking (MediaPipe): Phase 2 of the custom AR engine

_Written 2026-12-21. Scope of this phase: **camera integration and face tracking only.** There is no Filament, no 3D
rendering, no GLB handling and no catalogue work here. Nothing was committed._

## 0. Honest status (read this first)

| Area | Status | Evidence |
|---|---|---|
| Android: native session (CameraX + MediaPipe Face Landmarker), channel contract, lifecycle, permission, Camera Kit exclusion | **Implemented. Runs end to end on an emulator** (release build, R8 on). | Section 9 |
| Android: tracking a **real face** | **Not verified.** The emulator scene contains no face, so every run ended in `searching`. Landmarks, blendshapes, the matrix, and the sign of yaw/pitch/roll have never seen a real face. | Section 8, 10 |
| Android: performance | **No device benchmark exists.** Only emulator numbers (software GL, loaded host); they are not evidence for any target. | Section 9.3 |
| iOS (Swift + AVFoundation) | **Written, never compiled.** This machine has only the Command Line Tools (no Xcode, no iOS SDK). The pure-Swift maths IS compiled and tested on macOS. MediaPipe calls were checked against the real pod headers. | Section 7 |
| Flutter layer, smoothing, face-loss handling, debug view | Implemented and unit/widget tested. | Section 9 |
| Model licence | **UNVERIFIED.** See section 2. | Section 2 |

Nothing in this document claims that a tracking target (fps, latency, jitter, accuracy) is met.

## 1. What was built

```
Camera (CameraX / AVFoundation)  ->  MediaPipe Face Landmarker (LIVE_STREAM, 1 face)
        |  frames stay native; they never cross into Dart
        v
TrackingPipeline (native): validate -> matrix normalise -> pose -> One Euro smoothing -> face-loss grace period
        v
EventChannel  (results only: raw + smoothed channels, stats)
        v
Dart: FaceTrackingRepository -> FaceTrackingController (Riverpod) -> FaceTrackingState / FaceTrackingFrame
        v
Dev-only debug screen (flag-gated)
```

One native session owns **both** the camera and the tracker. The Flutter side only asks it to start and stop. This avoids a
second camera session and any per-frame image copy over a channel.

### Files

| Layer | Files |
|---|---|
| Android native (new) | `mobile/android/app/src/main/kotlin/com/newlooks/hairbeard/customar/`: `ArSessionRegistry`, `TrackingMath` (`PoseMath`), `OneEuroFilter`, `TrackingConfig`, `TrackingPipeline`, `TrackingEvents`, `FaceTracker`, `FaceTrackingSession`, `FaceTrackingPlugin`, `FaceTrackingPreviewView` |
| Android existing files touched | `MainActivity.kt` (register plugin), `camerakit/CameraKitHost.kt` (registry acquire/release, 2 hooks), `app/build.gradle.kts` (dependencies, release `proguardFiles`), `AndroidManifest.xml` (`tools:overrideLibrary`); new `app/proguard-rules.pro` |
| Flutter (new) | `mobile/lib/features/custom_ar/face_tracking/{domain,data,application,presentation}` |
| Flutter existing files touched | `routing/app_routes.dart`, `routing/app_router.dart` (flag-gated dev route), `features/settings/presentation/settings_screen.dart` (flag-gated "Developer" tile), `pubspec.yaml` (asset dir) |
| iOS (new) | `mobile/ios/Runner/CustomAr/{TrackingMath,FaceTrackingSession,FaceTrackingPlugin}.swift`; `ios/CustomArTests/{main.swift,run_tests.sh}` |
| iOS existing files touched | `AppDelegate.swift` (register plugin), `Runner.xcodeproj/project.pbxproj` (3 files + group, `plutil -lint` OK), `Podfile` (one pod line) |
| Assets | `mobile/assets/models/face_landmarker.task` |
| Tests | `mobile/android/app/src/test/...`, `mobile/test/custom_ar/face_tracking/`, `mobile/ios/CustomArTests/` |

Not touched: Camera Kit logic (only the two registry hooks), the 2D engine, automatic filter alignment, the camera UI,
capture, Explore/navigation, backend, admin, the GLB models, credentials, Lens Groups.

## 2. SDKs, model, licensing

| Item | Version / value | Notes |
|---|---|---|
| Android SDK | `com.google.mediapipe:tasks-vision:1.5.0` (Google Maven) | Code is Apache-2.0. AAR `minSdk` is **28**. |
| CameraX | 1.6.0 (`camera-core/camera2/lifecycle/view`) | Same version the Flutter `camera` plugin already pins. |
| iOS SDK | CocoaPods `MediaPipeTasksVision` **1.0.1** | The pod is marked **DEPRECATED** upstream (use Swift Package Manager). |
| Model | `face_landmarker.task` (float16), 3,758,596 bytes, SHA-256 `64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff` | Bundles face detector, 478-point landmark model, 52-value blendshape model and the geometry metadata. Shipped as **one** Flutter asset and read natively by both platforms; never downloaded. |
| Output | 478 landmarks (468 + 10 iris), 52 blendshapes, one 4x4 facial transformation matrix | The result has **no per-face confidence**; `confidence` is therefore `null`, never invented. |

**Model licence: UNVERIFIED.** The MediaPipe code is Apache-2.0 and the documentation page is CC-BY 4.0, but the model files
embed no licence metadata and I could not extract the text of the model card PDF. Before this ships, someone needs to read
the Face Landmarker model card terms and confirm that bundling and redistributing the `.task` file inside the app is allowed
(and record the attribution it requires). The model file is already in the repo as an asset, so this is a release gate, not a
background note.

**Pod / SDK mismatch to know about.** Android uses MediaPipe 1.5.0; the iOS pod is a different, older (1.0.x) build. The pod
`1.0.1` spec points at a tarball dated 2026-07-27, and it still has the Objective-C API. The MediaPipe repository replaced
the Objective-C API with a Swift/C API (SwiftPM only, swift-tools 6.2) between tags v1.2.3 and v1.4.0, so the two platforms
run different MediaPipe generations and model/runtime behaviour may differ slightly.

## 3. Android integration

### 3.1 minSdk (decision R1 from the audit; I applied the audit's recommendation, option b)

The app's `minSdk` stays **24**. MediaPipe `tasks-vision` and `tasks-core` 1.5.0 declare 28, so the manifest has
`<uses-sdk tools:overrideLibrary="com.google.mediapipe.tasks.vision, com.google.mediapipe.tasks.core"/>`, and every
MediaPipe class is only touched after a runtime check `Build.VERSION.SDK_INT >= 28` (`availability` and `start` report
`unsupported_sdk` below that). On API 24 to 27 the app behaves exactly as before and tracking is reported unavailable.
**This was decided by me, not you.** If you prefer raising minSdk to 28 (drops those devices from the whole app) or pinning an
older MediaPipe, say so; it is a small change. Not tested on any API 24 to 27 device.

### 3.2 Session

`FaceTrackingSession` binds a CameraX `Preview` + `ImageAnalysis` (RGBA_8888, `KEEP_ONLY_LATEST`, 4:3, a 3-bitmap ring)
to the activity lifecycle. Each frame is rotated upright **by the app** (`UprightFrame` + `FaceTrackingSession.toUpright`, into a
recycled bitmap) and MediaPipe is called with `detectAsync(upright, rotation 0)`.

> **Correction (Phase 4, 2026-12-22).** Phase 2 passed `ImageProcessingOptions.rotationDegrees` to MediaPipe instead. On the
> emulator that returned landmarks **and the pose matrix** in a frame turned ~90 degrees against the upright image (mesh centred on
> the face but rotated 90 degrees counter-clockwise, roll ~85 degrees, a vertical oval; it looked like a "false face" on the collar).
> Rotating the bitmap ourselves (the approach of Google's own sample) fixed it: roll -4, yaw 0 to 2, mesh aligned. Phase 2's tests
> used synthetic data and could not catch this. See `CUSTOM_AR_PROTOTYPE.md` section 3.

- One primary face (`numFaces = 1`).
- Frames are **dropped** (never queued) while the tracker is busy; the busy flag heals after 1 s if a result never returns.
- Timestamps are strictly increasing (MediaPipe requirement).
- Latest result wins when posting to the main thread (a slow UI never builds a backlog).
- Model loading runs on its own thread. Nothing blocks the UI thread.
- Delegate: **CPU by default.** GPU is opt-in (`gpu`/`auto`) and falls back to CPU if it cannot be created; the `ready`
  event says which one is actually running. GPU was not benchmarked on a device, so it is not the default.
- Back and front camera are both supported; switching restarts the session (`switchCamera`).
- Permission: requested on `start`; a denial returns `permission_denied`.
- Background: CameraX unbinds when the activity stops, and the Flutter controller also stops the session on
  `hidden`/`paused` and restarts it on `resumed` (not on `inactive`, e.g. a permission dialog).

### 3.3 Exactly one camera session

`ArSessionRegistry` (native, process-wide) lets only one owner hold the camera: `FACE_TRACKING` or `CAMERA_KIT`.
`CameraKitHost.attach` now acquires it (failing with `session_busy` if face tracking holds it) and `release` frees it;
`FaceTrackingPlugin.start` does the same in the other direction. Unit-tested (`registryAllowsOnlyOneOwnerAtATime`).

This guards Camera Kit versus tracking. It does **not** by itself stop the Flutter `camera` plugin (the 2D engine) from being
alive underneath. In practice the dev screen sits on the root navigator, reached from Settings, and the camera route is
not mounted at that moment, but that is a navigation fact, not an enforced rule. Phase 4 must route all three backends
through one owner.

### 3.4 Release builds: R8 keep rules (found on the emulator)

The first release build ran fine in the debug configuration but failed in release. Two separate R8 problems, both reproduced
on the emulator and fixed in `mobile/android/app/proguard-rules.pro` (wired through `proguardFiles` in the `release`
build type):

1. `RuntimeException: Field platform_ for G4.B not found` : R8 renamed the fields of MediaPipe's generated protobuf-lite
   messages, which the library reads by name. Fixed by keeping `com.google.mediapipe.**` and the fields of
   `GeneratedMessageLite` subclasses.
2. `ExceptionInInitializerError <- IllegalStateException: no caller found on the stack for: R3.d`: `R3.d` is Flogger's
   `FluentLogger`, whose caller lookup breaks once R8 inlines/renames the frames. Fixed by keeping
   `com.google.common.flogger.**`.

The AAR's own consumer rules cover only the mask tracker and `NativeResultCallback`; they are not enough for the Face
Landmarker. Without these rules **every release build would report `model_failed`.** The Camera Kit release path was not
re-run (see section 10).

### 3.5 Size

| Build | Size (bytes) |
|---|---|
| Release arm64 split APK before this phase (built 2026-12-20) | 79,516,939 |
| Release arm64 split APK now (MediaPipe + CameraX + 3.76 MB model + keep rules) | 105,960,595 (+26,443,656) |

The delta is dominated by native libraries (`libmediapipe_tasks_jni.so` about 12.8 MB, `libface_detector_v2_jni.so` about 8.5
MB, `libLiteRt.so` about 5.9 MB) plus the 3.76 MB model. arm64 only; other ABIs were not measured.

## 4. Frame processing and output conventions

Image space. Landmarks and the matrix are expressed for the **upright, un-mirrored** camera image. `mirrored` tells the
consumer whether the preview shows it flipped (front camera). `rotationDegrees` is the clockwise rotation the sensor image
needed to become upright (Android: 270 front, 90 back in portrait). On iOS the capture connection delivers upright buffers
(`rotationDegrees = 0`).

Pose matrix (verified in MediaPipe's source): uniform scale + rotation + translation, last row `[0 0 0 1]`; maps the
canonical face (centimetres) into a right-handed OpenGL-style camera space (+X right, +Y up, camera looks down -Z); assumes
a **63 degree vertical FOV**, near 1 cm, far 100 m, top-left origin. It is handed out **column-major** (element at
row `r`, column `c` is index `c*4 + r`); native code detects a row-major packing from the last row/column and transposes.
Scale **is** included in the matrix (audit question R8, answered).

Angles (derived from the matrix, degrees): yaw = `atan2(fx, fz)`, positive when the nose turns towards image right; pitch
positive when looking up; roll positive when the head tilts counter-clockwise in the un-mirrored image.
**These sign conventions are covered by synthetic rotations only (Kotlin, Swift and Dart tests). Phase 4 checked the roll/yaw
signs against a real photographed head on an emulator back camera (upright, roughly frontal: values near 0); yaw/pitch at large
angles and the front camera were NOT checked against a live face.** `FacePose.mirroredForDisplay()` flips yaw, roll and tx for the mirrored front preview.

## 5. Smoothing and face loss

One Euro filter (Casiez et al. 2012), ported from the 2D engine's Dart filter to Kotlin and Swift, configurable per channel:
landmarks, translation, rotation (as a **quaternion** with sign continuity, so q and -q never cause a jump), scale,
blendshapes. **RAW and SMOOTHED are always separate channels** in every event; with smoothing off, `smoothed` equals `raw`.

| Parameter | Default (min cutoff, beta) |
|---|---|
| landmarks | 1.0, 8.0 |
| translation | 1.0, 0.05 |
| rotation | 1.0, 3.0 |
| scale | 1.0, 0.01 |
| blendshapes | 2.0, 4.0 |
| `dCutoff` | 1.0 |

**These numbers are untuned starting points.** They give a sensible result in unit tests (jitter on a still synthetic face drops
below 60 percent of raw; lag under steady motion stays bounded), but a real face on a real device decides them.

Status: `searching` (no face yet) -> `tracking` -> `held` (no face this frame, inside `graceMs`, default 250 ms; the last
smoothed result is kept, raw is null) -> `lost` (grace exceeded; filters reset; no data). A returning face starts from a
clean state and never glides from the old position. Non-finite landmarks count as "no face" and are counted in
`invalidFrames`; a bad matrix keeps the landmarks but yields no pose.

## 6. Flutter communication contract (schema version 1)

MethodChannel `com.newlooks.hairbeard/customar/tracking`

| Method | Arguments | Result / errors |
|---|---|---|
| `availability` | none | `{available, reason?, platform}`; reasons `unsupported_sdk`, `no_camera`, `no_activity`, `unsupported_ios`, `plugin_missing` (Dart side) |
| `start` | `{front: bool, config: {...}}` | `{facing, canSwitch, requestedDelegate}`; errors `permission_denied`, `no_camera`, `session_busy`, `model_failed`, `camera_failed`, `unsupported_sdk` / `unsupported_ios` |
| `stop` | none | null (releases camera, model, threads; idempotent) |

EventChannel `.../tracking/events`: `ready {delegate, requestedDelegate, delegateFellBack}`, `frame`, `error {code, fatal}`.
Platform view `com.newlooks.hairbeard/customar_tracking_preview`: the live preview of the same session (CameraX
`PreviewView` on Android, `AVCaptureVideoPreviewLayer` on iOS).

`frame` event keys: `type, schema, timestampMs, frameWidth, frameHeight, rotationDegrees, mirrored, facing, status, faceFound,
confidence (always null), delegate, raw, smoothed, stats`. `raw`/`smoothed` = `{landmarks: Float32List (x,y,z interleaved),
blendshapes: {name: score}, matrix: Float32List(16, column-major), pose: {yaw, pitch, roll, scale, tx, ty, tz}}` or null.
`stats` = `{cameraFps, trackerFps, inferenceMs, droppedFrames, invalidFrames}`, all measured natively.

Dart parsing is strict: a frame with the wrong schema, non-positive size, a rotation outside {0, 90, 180, 270}, non-finite
numbers, or a "found" face without landmarks is **rejected and counted**, never repaired.

Dart structure (`lib/features/custom_ar/face_tracking/`): `FaceTrackingFrame`, `FaceLandmark`, `FacePose`,
`FaceTrackingConfig` (domain); `FaceTrackingRepository` + `MethodChannelFaceTrackingRepository` (data);
`FaceTrackingController` / `FaceTrackingProvider` (Riverpod, auto-dispose: leaving the screen always calls `stop`);
painter, preview and debug screen (presentation).

## 7. iOS

**Written, not compiled. This is a verified blocker, not a finished feature.**

Blocker: this machine has only the Xcode Command Line Tools. There is no Xcode, no iOS SDK, no simulator and no iPhone, so
`FaceTrackingSession.swift` and `FaceTrackingPlugin.swift` (which import AVFoundation, UIKit, Flutter and MediaPipe) have
never been type-checked. Only a syntax parse (`swiftc -parse`) ran on them.

What was verified:

- `TrackingMath.swift` (One Euro, pose maths, config, pipeline, events) imports Foundation only. It **is** compiled and
  tested on macOS: `mobile/ios/CustomArTests/run_tests.sh` ran **19 tests, 462 checks, 0 failures**. It mirrors the Kotlin
  tests so both platforms are held to the same behaviour.
- Every MediaPipe API call was compared against the headers of the real CocoaPods pod: I downloaded the `MediaPipeTasksVision`
  1.0.1 tarball and read `MPPFaceLandmarker.h`, `MPPFaceLandmarkerOptions.h`, `MPPFaceLandmarkerResult.h`, `MPPImage.h`,
  `MPPBaseOptions.h`, `MPPClassificationResult.h`, `MPPCategory.h`, `MPPLandmark.h`. The Swift names used
  (`FaceLandmarker`, `FaceLandmarkerOptions`, `faceLandmarkerLiveStreamDelegate`, `detectAsync(image:timestampInMilliseconds:)`,
  `MPImage(sampleBuffer:orientation:)`, `Delegate.CPU/.GPU`, `TransformMatrix.data/rows/columns`, `ResultCategory`) match
  those headers. Header agreement is not the same as a successful compile.
- `project.pbxproj` was edited by hand (3 build files, 3 file references, a `CustomAr` group, Runner Sources phase) and passes
  `plutil -lint`. It has not been opened in Xcode.
- `pod install` was **not** run, so the pod's coexistence with the existing ML Kit pods is unchecked.

Design (same contract as Android): AVCaptureSession + `AVCaptureVideoDataOutput` (BGRA, discard late frames) -> upright,
un-mirrored buffers via the connection rotation (portrait only in this phase) -> `MPImage` -> `detectAsync` -> same
pipeline -> same events. The model is found with `registrar.lookupKey(forAsset:)`, so no resource-phase edit was needed.
All MediaPipe code is inside `#if canImport(MediaPipeTasksVision)`; without the pod the plugin reports
`unsupported_ios` instead of faking results.

Known iOS gaps: landscape orientation is not handled (the dev screen is portrait); camera permission is the existing
`NSCameraUsageDescription`; the deprecated pod should eventually move to Swift Package Manager, which has a different
(Swift/C) API and needs a rewrite of `MediaPipeFaceEngine`.

## 8. What is NOT validated (needs a physical device)

1. A real face: landmark quality, matrix, blendshapes, all three angle signs and magnitudes, the 63 degree FOV assumption, the
   scale, front and back camera, glasses/beards/low light, large yaw behaviour.
2. fps, latency, CPU, memory, battery, thermals on real phones; CPU versus GPU delegate on real GPUs.
3. Smoothing parameter tuning (jitter versus lag) on a real face.
4. Orientation changes (landscape), multiple camera/permission transitions, background/foreground on real hardware.
5. Android 9 to 11 devices, API 24 to 27 fallback, low-RAM devices.
6. Everything on iOS: compile, pod install, run.
7. Camera Kit lenses (23 demo Lenses) after the manifest/Gradle/R8 changes: only compiled and unit-tested, not run.
8. The release-build R8 behaviour of Camera Kit and the other plugins with the new keep rules.

## 9. Verification results (all through the terminal)

### 9.1 Automated

| Check | Command | Result |
|---|---|---|
| Flutter tests, face tracking | `flutter test test/custom_ar` | **41 passed** |
| Flutter tests, whole app | `flutter test` | **772 passed, 17 skipped, 1 failed to load**: `test/widget_test.dart` is the stale template (`MyApp` does not exist). It failed to load before this work as well. |
| Static analysis | `flutter analyze --no-pub` | 2 issues, **both pre-existing** (`lib/routing/app_router.dart:1` unnecessary import; `test/widget_test.dart:16` `MyApp`). None in new code. |
| Kotlin unit tests | `./gradlew :app:testDebugUnitTest` (JDK 17) | **20 passed, 0 failed** (`PoseMathTest` 7, `TrackingPipelineTest` 13) |
| Android debug build | `flutter build apk --debug` | built |
| Android release build (R8) | `flutter build apk --release --split-per-abi --target-platform android-arm64` | built (after the keep rules, section 3.4) |
| Swift maths tests (host) | `mobile/ios/CustomArTests/run_tests.sh` | **19 tests, 462 checks, 0 failures** |
| iOS build | none | **not possible here (no Xcode)** |

Test coverage areas: `FaceTrackingFrame` parsing and 13 invalid-input cases, landmark normalisation and cover-fit mapping,
front-camera mirroring, rotation validation, head-pose conversion (round trips over 45 rotation combinations, quaternion
round trip, row-major detection, sign conventions), missing face / searching / held / lost, invalid and non-finite data,
lifecycle (start/stop/restart, permission denied, busy, unsupported, fatal error, stale start superseded by stop, dispose
releases the camera, background releases and foreground restarts, inactive does nothing), smoothing (jitter reduction,
bounded lag, disabled mode, reset on return, quaternion sign flip), native-to-Flutter event handling over a mocked
MethodChannel/EventChannel (valid frames delivered, invalid frames dropped and counted, `ready`/`error` routing).

A bug found by these tests and fixed: the debug screen's `hidden` then `paused` lifecycle events could overwrite the
"was running" flag after the first stop finished, so tracking would not restart on resume.

### 9.2 Emulator run (Pixel_7a AVD, API 34, arm64, headless, release build, no physical device)

Because the app needs a login I could not use, I ran a **temporary** entrypoint that mounts only the debug screen; it was
deleted afterwards and is not in the repo. Observed:

- Model loads in release (after the keep rules); the live preview shows; status `searching`; front camera
  `rotation 270, mirrored true, front, 480x640`; back camera `rotation 90, mirrored false, back`; `delegate: cpu`.
- Camera switch: the front camera client disconnects and the back one connects (`dumpsys media.camera`).
- Home button: the camera client disconnects (after about 12 s on this slow emulator); returning reconnects and tracking resumes.
- GPU opt-in: delegate reports `gpu` (LiteRT OpenGL) and runs, but extremely slowly on the software GL emulator.

This proves the plumbing (model load, camera, preview, events, switch, lifecycle) and **proves nothing about tracking a face**.

### 9.3 Performance

| Measurement | Value | How good is this evidence |
|---|---|---|
| Emulator, front camera, CPU, no face | camera 8.8 fps, tracker 5.1 fps, latency 38.2 ms, 24 dropped | Emulated camera, software GL, host under load. **Not a device number.** |
| Emulator, back camera, CPU (host busier) | camera 2.9 fps, tracker 0.7 fps, latency 329 ms | Same. Varies several times over between runs. |
| Emulator, back camera, GPU delegate | tracker 0.8 fps, latency 2059 ms | Software OpenGL; only shows that GPU initialises. |
| Physical device | **none measured** | The Phase-2 target (stable pose stream at logged fps/latency) is **not demonstrated**. |

The numbers are shown in the dev screen (camera fps, tracker fps, delivered fps, latency, dropped, invalid), measured
natively, so the same panel will give the real figures on a phone.

## 10. Debug visualisation (dev only)

`FaceTrackingDebugScreen` shows the live preview, landmarks, face oval, eyes/brows/iris/lips/nose, jawline and cheek
points, head-pose axes, FPS and latency, status, delegate, image size/rotation/mirroring, and the raw versus smoothed pose.
Toggles: raw/smoothed view, overlay groups, smoothing, GPU delegate, camera switch.

It is **not** in the production UI. The route (`/dev/face-tracking`) and the Settings "Developer" tile exist only in builds
made with `--dart-define=FACE_TRACKING_DEBUG=true`; the default is `false`, so production builds contain neither. Text is
English only on purpose (developer tool).

## 11. Decisions and risks for you

1. **minSdk handling** (3.1): I chose "keep 24, gate at runtime". Confirm or change.
2. **Model licence** (2): needs a human read of the model card before release.
3. **iOS MediaPipe distribution** (7): the deprecated pod with the Objective-C API (what is written) versus Swift Package
   Manager with the new Swift API (needs a rewrite and a Swift 6.2 toolchain). I picked the pod because it is the one I could
   verify against real headers.
4. **R8 keep rules** (3.4) are broad (`com.google.mediapipe.**`). They are the safe fix; they could be narrowed later with
   device testing and a release-mode smoke test.
5. **Camera ownership** (3.3) is only enforced for Camera Kit versus tracking.
6. The emulator I used had its New Looks debug build uninstalled (the AVD data partition was too full to replace it); the
   AVD is otherwise unchanged and was shut down.

## 12. Next step

Phase 3 (Filament rendering) is not started and should wait for a decision on 1 to 3 above and, ideally, a physical-device
pass of this phase: install a build with `--dart-define=FACE_TRACKING_DEBUG=true`, open Settings -> Developer -> Face
tracking, and check items 1 to 3 of section 8.
