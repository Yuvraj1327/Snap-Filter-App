# Custom Offline 3D AR Engine: Project Audit and Architecture (Prompt 1 of 5)

_Written 2026-12-20. Scope: **audit, research and architecture only.** No source file, dependency, credential, backend
setting, database object or 3D asset was changed, and nothing was committed. **The custom AR engine does not exist yet.**
Nothing in this document is a measured result of such an engine; every performance figure is a proposal to be benchmarked._

> **Update 2026-12-21 (Phase 2).** Sections 1 to 14 below are the Phase 1 audit as written on 2026-12-20; they are kept
> unchanged except where marked "(Phase 2)". The sentence above ("No source file ... was changed") describes Phase 1 only.
> Phase 2 added on-device MediaPipe face tracking (camera + tracking, no rendering); see the new section **15** here and
> the full report in [`MEDIAPIPE_FACE_TRACKING.md`](MEDIAPIPE_FACE_TRACKING.md).
>
> **Update 2026-12-21 (Phase 3).** Phase 3 added the native Filament 3D renderer (Android implemented and run on an emulator; iOS
> written but never compiled) and a dev-only renderer screen; see the new section **16** and
> [`FILAMENT_3D_RENDERER.md`](FILAMENT_3D_RENDERER.md). **Still true: there is no hairstyle/beard alignment and no physical-device
> measurement of anything.**
>
> **Update 2026-12-22 (Phase 4).** Phase 4 built the first two live 3D filters (Classic Short hair, Short Boxed Beard) on the Phase 2/3 stack,
> found and fixed a real Phase 2 rotation bug, and ran on an emulator only; see section **17** and
> [`CUSTOM_AR_PROTOTYPE.md`](CUSTOM_AR_PROTOTYPE.md). **Still true: no physical-device test of anything, no sign-off on FPS or tracking quality, iOS not built.**

## How to read the evidence tags

| Tag | Meaning |
|---|---|
| **[V]** | Verified in this audit: I read the file, ran the read-only command, or fetched the vendor's artifact/metadata (source named). |
| **[D]** | Taken from the project's own docs/README and **not** re-verified here. |
| **[U]** | Unverified or inferred. Must be confirmed in the phase named next to it. |

---

## 0. Summary, and three things that differ from the brief

**Recommendation.** Build the pipeline you proposed, with four refinements: (1) one **native** session owns camera, tracking and
rendering, so no camera frame ever crosses into Dart; (2) tracking and rendering run on separate threads joined by a
latest-pose slot, never a queue; (3) the camera frame is drawn **by Filament** (preferred, gated by a Prompt 3 spike) so preview,
pose and capture are one synchronised image; (4) Flutter shows the result through a `Texture` widget, not a platform view.
It plugs into the app exactly the way Camera Kit does today (a `CameraOwningArEngine`), so the two coexist and the 2D engine stays the fallback.

**Differences between the brief and the repository (please read):**

1. **iOS has no Camera Kit and no Swift bridge today.** [V] `mobile/ios/Runner/AppDelegate.swift` only registers Flutter plugins; there are
   no Swift files besides it and the test stub, no `Pods/` directory, and no Camera Kit dependency. Camera Kit is **Android only** (Kotlin
   bridge in `mobile/android/.../camerakit/`) and `MethodChannelCameraKitBridge` returns "unavailable" off Android. [D] The docs add that a separate iOS
   Snap token was never supplied. On iOS the app is 2D-only today, so there is no Snap fallback to lean on there.
2. **Camera Kit has been run on an Android emulator only** [D: `SNAP_CAMERA_KIT_INTEGRATION.md`], never on a physical device, and no hairstyle/beard Lens exists (only the 23 demo Lenses;
   the ten GLBs have not been turned into `.lens` packages). "Working" means "working on an emulator with demo Lenses".
3. **This machine cannot build iOS and has no test phone attached.** [V] `xcodebuild` fails (only the Command Line Tools are installed, no Xcode);
   `adb devices` lists nothing; no iOS device tooling. Android emulator images exist in the SDK. Everything iOS in Prompts 2-5 needs a Mac with Xcode and a physical iPhone.

**Biggest technical risks, ranked:** (a) Android `minSdk`: MediaPipe `tasks-vision` ≥ 1.4.0 requires API 28, the app builds with 24 (section 11);
(b) iOS Filament is a C++ library with no Swift/SwiftPM package and its CocoaPods release is stale (section 6);
(c) beard conformance to the jaw needs asset re-authoring (skinning or face-UV baking) that the current GLBs do not have (sections 3 and 8);
(d) hair-card alpha sorting and overdraw on mobile GPUs (section 3); (e) the real-world accuracy of MediaPipe's pose scale/depth, which depends on camera intrinsics (section 8).

---

## 1. Existing architecture analysis

| Area | Finding |
|---|---|
| Flutter | [V] Flutter 3.38.6 / Dart 3.10.7 (Jan 2026 stable), Riverpod 3.3.2 (`Notifier`), go_router 17, feature-first folders under `mobile/lib/features/`. |
| Android | [V] AGP 8.11.1, Gradle 8.14, Kotlin 2.2.20, Java 17 bytecode, `minSdk = flutter.minSdkVersion` = **24** (Flutter default; from the Flutter SDK source), `compileSdk/targetSdk` = Flutter defaults (36 per docs [D]), applicationId `com.newlooks.hairbeard`. |
| iOS | [V] Deployment target **15.5** (set by Google ML Kit's requirement), Swift 5.0, `use_frameworks!`, bundle id `com.newlooks.hairbeard`, portrait only, `NSCameraUsageDescription` present. Never built here (no Xcode). |
| Backend | [V] FastAPI 0.166 + psycopg + Pillow; routes under `backend/app/api/v1/endpoints/` (`filters.py`, `admin/catalog.py`). |
| Database | [V] Supabase Postgres; `public.filters` has `asset_path`, `thumbnail_path`, `preview_path`, `kind`, `placement` (jsonb, 2D schema v2), `original_path`, `asset_meta`, `provider` (`overlay_2d`/`snap_lens`/`model_3d`), `lens_id`, `lens_group_id`. |
| Storage | [V] Buckets `filter-assets` (private, **no size or MIME limit**), `filter-previews` (private, 2 MiB, PNG/JPEG/WebP), `filter-originals` (private, 8 MiB, PNG/WebP). A GLB fits `filter-assets` without a bucket change. |
| Admin | [V] React/Vite; `AutoFilterUpload.jsx` posts a raw PNG/WebP body to `POST /api/v1/admin/filters/auto` (8 MB cap, image-only). No 3D upload and no Lens-registration form exists. |
| Camera Kit | [V] `com.snap.camerakit:*:1.51.0` (camerakit, camerakit-kotlin, lenses-bundle, support-camerax) in `app/build.gradle.kts`; staging/production tokens injected from git-ignored `android/snap.properties` (not opened or printed in this audit). |
| Release APK | [V] Existing arm64 release APK: **79.5 MB** (`app-arm64-v8a-release.apk`, 79,516,939 bytes). [D] It was 39.3 MB before Camera Kit. |
| Toolchain | [V] Default JDK is 25.0.3, which breaks Kotlin 2.2.20; Temurin 17 is installed and must be used. Blender is installed (`/opt/homebrew/bin/blender`); CocoaPods is installed. |
| Health | [V] `flutter analyze --no-pub`: 2 issues, both pre-existing and known (`app_router.dart` unnecessary import; stale `test/widget_test.dart` referencing `MyApp`). `git status` was clean before and after this audit. |

Doc drift to be aware of: the root `README.md` still says "AR SDK not decided / 0 filters integrated"; `AR_SDK_EVALUATION.md` carries a banner saying Camera Kit
was chosen. `SNAP_CAMERA_KIT_INTEGRATION.md` and `EXPLORE_UNIFIED_LIBRARY.md` are the accurate ones.

## 2. Existing camera and filter implementation

**The seam we will reuse.** [V] `CameraScreenController` (`camera_controller.dart`, 586 lines) is a Riverpod `Notifier` that always holds a matched
pair `(CameraService, ArEngine)`:

| Backend (`CameraBackend`) | `CameraService` | `ArEngine` | Who owns the camera | Frames to Dart? |
|---|---|---|---|---|
| `overlay` (2D) | `CameraPluginService` (`camera` 0.12.0+2 → `camera_android_camerax` 0.7.2 / `camera_avfoundation` 0.10.3) | `OverlayArEngine` (draws a PNG/WebP with a mesh warp) | Flutter plugin | **Yes**: NV21/BGRA bytes are copied to Dart each frame, ML Kit runs in a Dart isolate path, throttled by `AdaptiveThrottle` (10-15 fps) |
| `cameraKit` | `CameraKitCameraService` | `CameraKitArEngine implements CameraOwningArEngine` | Native `CameraKitHost` | No |

- `initialize()` → `_chooseBackend()` closes the previous pair's camera **before** opening the next one, so only one camera session exists; a generation counter drops late results; `onBackground()` releases the camera, `onForeground()` re-opens.
- `CameraOwningArEngine` (a marker interface) tells the controller: don't open the Flutter camera, don't run ML Kit, capture already contains the filter.
- Camera Kit's fallback rule: a fatal native event or an `unavailable` open sets `_kitFailed` and the screen uses the 2D engine until it is left.
- `camera_screen.dart` shows `camera.buildPreview()` full-bleed for owning engines (cover-fit for the plugin camera), then `engine.buildOverlay()` on top, then the existing top/bottom bars and `FilterBrowser`. Portrait locked. Lifecycle via `WidgetsBindingObserver`.
- **Permissions:** the plugin asks on first open (Android `CAMERA`; iOS `NSCameraUsageDescription`); Camera Kit's host asks natively and reports `permission_denied`/`no_camera`.
- **Capture and saving:** `capture()` → `_camera.capture()`; for a camera-owning engine the returned path is saved as is; otherwise `_engine.composeCapture()` (2D) → `GallerySaver` (`gal` 2.3.3, MediaStore/Photos, never uploaded).
- **2D alignment:** [D/V] `placement_v2.dart` (332 lines) places a picture from ML Kit's box/landmarks with roll from the eye line, yaw from nose position (10×8 cylinder mesh via `drawVertices`), beard jaw-fit rows, One Euro smoothing (`one_euro_filter.dart`), hold 250 ms then fade 200 ms. Backend computes `placement` v2 per image (alpha-mask geometry, Pillow only). Real-face accuracy unverified.
- **Catalogue:** `FilterSource { overlay2d, snapAr, ar3d }` with `usesCameraKit => this != overlay2d`. **Today `ar3d` means "a 3D look published as a Snap Lens"**; the UI badge is "3D AR". A custom-engine GLB is a *different* thing and must not reuse that meaning (section 7).
- **Native channels today:** only Camera Kit (`com.newlooks.hairbeard/camerakit`, `.../events`, platform view `.../camerakit_preview`, hybrid composition).

## 3. Existing GLB asset assessment

All numbers below were measured by a stdlib GLB parser I wrote in the scratchpad (`inspect_glb.py`, read-only; files untouched). They agree with `lens_studio/assets/report.json`.

| Model | Kind | Triangles | Vertices | GLB | Textures (PNG, embedded) | Size W×H×D (cm) | Y range (cm) |
|---|---|---:|---:|---:|---|---|---|
| classic_short | hair | 28,672 | 26,717 | 1.08 MiB | 8×8 cap + 256×512 | 16.4×15.3×19.1 | -2.4…12.9 |
| textured_crop | hair | 29,274 | 27,619 | 1.09 MiB | 8×8 + 256×512 | 16.5×16.9×21.9 | -2.2…14.6 |
| side_part | hair | 30,172 | 28,517 | 1.14 MiB | 8×8 + 256×512 | 18.5×17.2×19.7 | -2.3…14.9 |
| modern_quiff | hair | 31,172 | 29,717 | 1.18 MiB | 8×8 + 256×512 | 16.5×17.8×18.5 | -1.7…16.1 |
| curly_top | hair | 31,954 | 28,799 | 1.14 MiB | 8×8 + 256×512 | 19.5×20.1×22.8 | -1.9…18.3 |
| light_stubble | beard | 5,620 | 3,005 | 1.39 MiB | 1024×1024 | 14.1×9.3×7.6 | -11.7…-2.4 |
| short_boxed_beard | beard | 17,616 | 18,003 | 2.66 MiB | 256×512 + 1024×1024 | 15.7×10.5×9.4 | -12.9…-2.4 |
| full_beard | beard | 20,816 | 22,003 | 2.82 MiB | 256×512 + 1024×1024 | 18.3×14.4×10.6 | -16.8…-2.4 |
| goatee | beard | 6,462 | 7,187 | 2.00 MiB | 256×512 + 1024×1024 | 8.3×12.2×8.1 | -16.2…-3.9 |
| mustache | beard | 4,848 | 5,599 | 1.43 MiB | 256×512 + 1024×1024 | 9.9×3.8×9.5 | -7.4…-3.6 |

Total: 16.7 MB for all ten.

**Structure.** Two meshes per model (hair: scalp-cap + cards; beard: cards + skin "shell"; stubble: shell only), 16-bit indices, attributes `POSITION`, `NORMAL`, `TEXCOORD_0` only
(no tangents, no vertex colours). **No skins, no joints, no morph targets, no animations, no cameras, no lights.** One extension, `KHR_materials_specular`, listed in `extensionsUsed` (not `extensionsRequired`).
Exporter: Khronos glTF Blender I/O 5.3.43. Materials: non-metallic (metallic 0), roughness 0.62 (cards) / 0.70 (cap) / 0.75 (shell), **every material is `alphaMode: BLEND`**, cards double-sided, base-colour texture only (no normal/ORM maps).

**Coordinate system and units.** [V] glTF convention: metres, **Y up, face toward +Z**, origin at the middle of the skull. The generator's reference head (Blender axes, from `generate_filters.py`) is an ellipsoid 15.6 cm wide × 19.0 deep × 23.0 tall with a jaw ellipsoid bottoming at 11.8 cm below the origin. (I initially misread the axis order; the script's comment gives "width/2, depth/2, height/2".)

**Head-fit compatibility, measured against MediaPipe's canonical face mesh.** [V] I fetched `canonical_face_model.obj` (468 vertices) from the MediaPipe repo. It is in **centimetres**, face toward +Z, Y up:

| Landmark | Canonical position (cm) |
|---|---|
| 1 nose tip | (0.00, -1.13, 7.48) |
| 10 forehead top | (0.00, 8.26, 4.48) |
| 152 chin | (0.00, -9.40, 4.26) |
| 234 / 454 cheek edges | (∓7.66, 0.67, -2.44) |
| full extent | x ±7.74, y -9.40…8.26, z -2.44…7.59 |

Same handedness and up/forward axes as the GLBs, so **no axis flip is needed, only a fixed uniform scale (×100: m→cm) plus a per-asset translation** (the GLB origin is mid-skull; the canonical origin sits near the
middle of the face mesh, ~2.4 cm behind the cheek edges). Face width is 15.3 cm canonical vs 15.6 cm in the reference head: close. **The offset must be fitted per asset**, not guessed. The reference head is a stylised ellipsoid (not a scan), so a real face will differ.

**Suitable for real-time AR? Verdict: usable as development fixtures, not as shipping assets.**

| Concern | Assessment |
|---|---|
| Triangle count | Hair 28.7-32 k, full beard 20.8 k. Typical mobile AR hair budgets are far lower, **but I have no benchmark for these GPUs** [U]. Working proposal (to validate in Prompt 3/4): ≤ 15 k hair, ≤ 10 k beard. Cards are cheap per triangle but cause overdraw. |
| Alpha blending | All `BLEND`, double-sided, ~1,750-1,900 overlapping cards in one primitive. Filament sorts per renderable, not per triangle, so card-on-card order artifacts (popping, halos) are likely. Fix in the asset pipeline: `alphaMode: MASK` (or opaque cap + masked cards) with alpha-to-coverage under MSAA [U: confirm in Filament material docs, Prompt 3]. Expect re-export. |
| Textures | Beard shells are 1024² PNG (1.2-2.0 MB each, ~5 MB GPU with mips each); fine for memory, heavy for download. Plan KTX2/Basis (gltfio ships a `Ktx2Provider`, [V] README) or WebP; compress for ETC2/ASTC. |
| Beard conformance | **Rigid only.** [D/V] The shell UV is a planar layout (u = x, v = z), not the face-mesh UV; no joints or morphs. The beard cannot follow a jaw opening, a smile or cheeks. This is the main limitation. |
| Hairline | [V from renders] Stair-stepped hairline, flat ribbon cards, no anisotropic highlights, no physics. Renders in `previews/` are Blender Cycles, not real-time; the Filament look will differ. |
| Lips | [D] Short boxed beard can cover the lips (no mouth cut-out in cards). |
| Licensing | Fully procedural, no third-party model/texture/add-on [D]. |

Do **not** regenerate these; Prompt 5 will derive "runtime variants" (re-exported copies) next to them, never over them.

## 4. Recommended technology stack and versions

All versions below were read from Maven Central / Google Maven / CocoaPods trunk / GitHub on 2026-12-20 [V].

| Component | Recommendation | Evidence / notes |
|---|---|---|
| Face tracking, Android | `com.google.mediapipe:tasks-vision` **1.5.0** (Google Maven, updated 2026-12-18) | `minSdk` **28** in its AAR manifest. Versions 1.0.0 and 1.2.3 declare **24**; 1.4.0 and 1.5.0 declare **28**. Depends on `tasks-core` 1.5.0 (AAR 18.9 MB all ABIs; the 1.2.3 core was 32.6 MB). Apache-2.0 (repo licence field). |
| Face tracking, iOS | `MediaPipeTasksVision` **1.0.1** (2026-11-11); podspec says **iOS 15.0**, licence Apache | CocoaPods spec is flagged **DEPRECATED, "use Swift Package Manager"** (`google-ai-edge/mediapipe`). Project target 15.5 satisfies it. Flutter-with-SwiftPM for an app-level native dependency: [U] verify in Prompt 2; fallback is the deprecated pod. |
| Model | `face_landmarker.task` (float16), **3,758,596 bytes** | Bundle as an asset (offline). Outputs: 478 landmarks (468 + 10 iris), 52 blendshape scores, and a 4×4 facial transformation matrix per face [V: Google AI Edge docs]. Model-file licence/terms: [U] read the model card before shipping. |
| 3D renderer | **Google Filament 1.82.0** (2026-12-14), Apache-2.0 | Android: `filament-android`, `gltfio-android`, `filament-utils-android` all 1.82.0 on Maven Central (AARs 5.3 / 6.7 / 1.2 MB, all ABIs, before per-ABI splitting). iOS: release tarball `filament-v1.82.0-ios.tgz` (32.1 MB); the CocoaPods `Filament` pod is **stale at 1.72.0**, so consume the tarball or build from source. `gltfio` references `KHR_materials_specular` in `AssetLoader.cpp` [V]; our GLBs don't *require* it anyway. Android `minSdk` of Filament: [U] (my AAR download was truncated); the hardware-buffer camera path needs API 26+. |
| Android camera | **CameraX 1.6.0** (`camera-core/camera2/lifecycle`) | [V] This is what `camera_android_camerax` 0.7.2 already pins; Camera Kit's `support-camerax` brings 1.4.2 and Gradle resolves the highest. Latest stable on Google Maven is 1.7.0 (1.8.0-alpha01 exists). **Do not bump in this project**; stay on what the camera plugin resolves, to keep one CameraX. |
| iOS camera | AVFoundation `AVCaptureSession` + `AVCaptureVideoDataOutput` (BGRA, `alwaysDiscardsLateVideoFrames`) | System framework, no dependency. |
| Flutter bridge | Own plugin code in `android/` (Kotlin) and `ios/Runner` (Swift + Obj-C++ shim): `MethodChannel` + `EventChannel` + `Texture` widget | See section 7. |
| 3D asset tooling | Blender 4.2+ headless Python (already installed) | Re-export runtime GLBs; glTF validator in CI. |

**Rejected or deferred alternatives**

| Alternative | Why not (now) |
|---|---|
| `thermion_flutter` 0.8.0 (Filament for Flutter, Apache-2.0) | [V] needs Flutter ≥ 3.44 / Dart ≥ 3.12; project is on 3.38.6. Upgrading Flutter is out of scope and risky. Also gives us no camera/tracking pipeline. |
| `flutter_scene` 0.25.1 / Flutter GPU | [V] needs Flutter ≥ 3.47.6; Flutter GPU is not a production path. |
| Dart-side MediaPipe wrappers (`mediapipe_face_mesh`, `face_detection_tflite`) | Community packages; frames would cross into Dart (the cost we are trying to remove); we need the pose matrix and native zero-copy. |
| ML Kit Face Mesh (`google_mlkit_face_mesh_detection`) | [V] Google marks the API **beta, no SLA, may break compatibility**; 468 points only, no pose matrix/blendshapes in the documented output. |
| ARCore Augmented Faces / ARKit face tracking | [U] Not re-verified here. Two different SDKs and asset paths, device-capability gating (ARCore availability; ARKit needs TrueDepth hardware for face tracking), and no shared code. Keep as a *future per-platform upgrade*, not the base. |
| Keep building Lenses in Lens Studio | Manual GUI, no CLI, requires Snap account and Lens Group publishing, online, vendor terms. This is exactly what the brief wants to leave. |

## 5. Android architecture

```
CameraX ImageAnalysis (RGBA_8888, KEEP_ONLY_LATEST, own executor)  ─┐
CameraX Preview                                                     │ (option A only)
                                                                    ▼
   FaceTracker (MediaPipe FaceLandmarker, LIVE_STREAM, GPU delegate → CPU fallback)
        result{timestamp, 478 landmarks, 52 blendshapes, 4×4 matrix}
                                                                    ▼
   PoseSolver  — matrix → (translation, rotation, scale); face width; filters; prediction
        │ writes the newest pose into a lock-free "latest pose" slot (AtomicReference)
        ▼
   FilamentRenderer (render thread, Choreographer-paced)
        scene: [camera background] + head occluder (depth only) + hair/beard renderables
        view blend = TRANSLUCENT, MSAA on, SwapChain on the Surface from Flutter's SurfaceProducer
        ▼
   Flutter Texture(textureId)  ← frames; UI (buttons, filter strip) is ordinary Flutter on top
```

- **Packages (proposed):** `com.newlooks.hairbeard.customar` with `CustomArPlugin` (channels, availability, lifecycle), `CustomArSession` (owns CameraX + tracker + renderer; one instance), `FaceTracker`, `PoseSolver`, `FilamentRenderer`, `AssetCache`. Mirrors the Camera Kit package so reviewers can compare.
- **Session rule:** a process-wide `ArSessionRegistry` (Kotlin object). `CameraKitHost.attach`, the Flutter camera plugin path and `CustomArSession.start` each take it; a second taker is refused with `session_busy`. This is a native backstop to the Dart controller's close-then-open order.
- **Camera background, two options (decision gated by the Prompt 3 spike):**

| | A. CameraX `PreviewView` under a transparent Filament surface | B. Filament draws the camera frame itself (recommended target) |
|---|---|---|
| Sync | Preview shows the newest frame; the pose is from an older one → visible lag on fast turns; mitigated by pose prediction | The frame is drawn together with the pose computed from that exact frame → no relative lag (the whole image is delayed by tracker latency instead) |
| Capture | Needs a camera still + Filament read-back composited and aligned | Read back one framebuffer (`SwapChain` `CONFIG_READABLE`) → what you saw is what you save |
| Flip/lifecycle | Two views to coordinate | One surface |
| Cost | Lowest risk, fastest to a prototype | Per-frame upload of the analysis frame (720p RGBA ≈ 3.7 MB) or the AHardwareBuffer path; **cost unmeasured** |
| Filament API | Standard | `Stream`/`setAcquiredImage` (AHardwareBuffer, API 26+) is the supported route; the SurfaceTexture "NATIVE" stream is marked deprecated in `Stream.h` [V] |

- **Frame budget thinking (no promise):** analysis at 720p-class, tracker ~one frame in flight, renderer independent of tracker (renders every vsync with the latest filtered pose, so rendering stays smooth even if tracking is slower).
- **Intrinsics:** the Filament camera needs the real field of view. Read `LENS_INFO_AVAILABLE_FOCAL_LENGTHS` + `SENSOR_INFO_PHYSICAL_SIZE` through Camera2 interop; MediaPipe's pose is metric only if its assumed FOV matches. **[U] which FOV MediaPipe's Face Landmarker assumes, and whether the matrix includes face-size scale: measure in Prompt 2.**
- **Delivery size:** use `abiFilters`/App Bundle (arm64-v8a) so the 18.9 MB core + Filament AARs don't ship for every ABI. The Camera Kit precedent: +40 MB. Expected delta for this stack: [U] measure in Prompt 3.

## 6. iOS architecture

```
AVCaptureSession (front/back, BGRA, 720p-class, portrait)
   └─ AVCaptureVideoDataOutput (alwaysDiscardsLateVideoFrames = true, serial queue)
        ├─ MPImage(sampleBuffer:orientation:) → FaceLandmarker (LIVE_STREAM, timestamped) → PoseSolver (Swift)
        └─ CVPixelBuffer → Filament Metal backend (external image/background)
   Filament renders into a CVPixelBuffer swap chain → FlutterTexture.copyPixelBuffer → Flutter Texture widget
```

- **Filament on iOS is C++.** [V] The public API is C++ headers; the supported delivery is a tarball with static libs, and the Metal backend is the iOS backend. Swift cannot call it directly in a robust way, so plan a thin **Objective-C++ shim** (`FilamentBridge.mm`) exposing a small C-style/ObjC API to Swift. This is the largest single iOS work item.
- `SwapChain::CONFIG_APPLE_CVPIXELBUFFER` is real and **Metal-only** [V: `SwapChain.h`], which fits a `FlutterTexture` pixel buffer. Whether the current release imports a camera `CVPixelBuffer` as a texture without a copy: [U], Prompt 3.
- **MediaPipe iOS:** `MPImage` from the sample buffer with orientation; `detectAsync` with a monotonically increasing timestamp (API per Google's iOS guide; confirm exact signatures in Prompt 2). SwiftPM vs deprecated pod: section 4.
- **Simulator:** no camera on the simulator, and the old Filament pod excluded arm64 simulator slices [V: 1.9.9 podspec; re-check for 1.82]. Treat the **physical iPhone as the only test target.**
- **Camera Kit on iOS does not exist** (section 0), so on iOS the custom engine's fallback is the 2D engine only.
- **Blocker:** no Xcode on this machine.

## 7. Flutter integration architecture

**New code lives beside, not inside, the existing engines.**

```
lib/features/camera/
  data/custom_ar_bridge.dart          MethodChannel 'com.newlooks.hairbeard/customar' (+ /events) — only Dart code that talks to native
  data/custom_ar_camera_service.dart  CameraService: open/close/flip/capture via the bridge; buildPreview() = Texture(textureId)
  ar/custom_ar_engine.dart            class CustomArEngine implements CameraOwningArEngine (applyFilter(glb path + alignment), onFaces unused)
  domain/ar_models.dart               + Custom3dAsset {glbPath, alignment}
```

- **Controller change (small, deliberate):** `CameraBackend` gains `customAr`; `_chooseBackend()` becomes a table of `ArBackend { id, availability(), camera, engine }` instead of two hard-coded pairs. Selection order: user's explicit choice → by filter source → default (today Camera Kit if available; unchanged until we decide otherwise). The existing close-before-open, generation counter, `_kitFailed`-style per-engine failure flag and lifecycle code are reused as is.
- **Fallback chain:** `customAr` unavailable/fatal → 2D overlay engine (a GLB means nothing to Camera Kit). Camera Kit and 2D keep their behaviour. Only one camera session at a time, enforced in Dart (existing order) **and** natively (`ArSessionRegistry`).
- **Channel contract (draft):** methods `availability{reason}`, `prepare{front}` → `{textureId, aspect, canSwitch}`, `loadAsset{glbPath, alignment}`, `clearAsset`, `capture` → file path, `release`; events `trackingState{found|lost}`, `fps{tracker,render}` (debug), `error{code,fatal}`. Same event-driven fatal-error pattern as Camera Kit.
- **Rendering integration: `Texture` widget, not PlatformView.** Android: `TextureRegistry.createSurfaceProducer()` (present in Flutter 3.38's `TextureRegistry` [V]) gives a `Surface` for Filament's swap chain; iOS: `FlutterTexture` + `CVPixelBuffer`. Reasons: no hybrid-composition/z-order cost, Flutter widgets overlay freely, one code path to read back for capture. Costs: handle surface re-creation callbacks; one extra GPU-to-GPU hop. Fallback if a device misbehaves: a PlatformView `SurfaceView` (what Camera Kit uses today).
- **Catalogue/backend (Prompt 5, not now):** add a **new** provider value (e.g. `model_glb`) rather than overloading `model_3d`, which today means "published as a Lens". It needs a migration (the `filters_provider_valid` CHECK lists three values; `filters_active_requires_assets` only exempts non-`overlay_2d` providers from the asset requirement, so a GLB filter would need its own rule), a GLB upload endpoint (the current `/admin/filters/auto` is image-only, 8 MB), an `ar_alignment` JSON column, and a `FilterSource.customAr3d` that does **not** make `usesCameraKit` true. All additive and reversible, following the existing migration/rollback pattern.
- **Where GLBs live:** Supabase Storage (`filter-assets`), downloaded on first use and cached on device (same pattern as `FilterAssetCache`), plus **one or two bundled starter looks** so a first run with no network works. Do not bundle all models in the APK/IPA.

## 8. Face tracking and 3D alignment approach

**Evaluation of the proposed pipeline** (Camera → MediaPipe → pose → alignment → Filament → Flutter): sound. The refinements are in sections 5-7. The alternative worth taking seriously, "keep rendering in Flutter / per-platform ARCore+ARKit", loses on Flutter-version constraints and duplicated asset paths (section 4).

**Transform chain.** `p_camera = T_face(t) · C_asset · S · p_glb`, where `p_glb` is in metres; `S` is ×100 (to the canonical centimetre space); `C_asset` is a **per-asset fixed offset and head-size factor** fitted in Blender against the canonical mesh and stored as alignment metadata; `T_face(t)` is MediaPipe's 4×4 matrix (canonical → camera space). Optional per-user width correction from landmarks 234↔454 versus the canonical 15.3 cm. Whether `T_face` already carries a scale term: **yes, a uniform scale (Phase 2, verified in MediaPipe's source); see section 15.**

**How each requirement is met**

| Requirement | Approach |
|---|---|
| Hair attaches to the head | Rigid child of the head pose; origin calibrated so the hairline meets the forehead (landmark 10 region) and the sides meet the temples (127/356, 234/454). A fitted `C_asset` per style, not a global constant. |
| Beards conform to face/jaw | **Tier 1 (Prompt 4):** rigid, anchored by chin (152), mouth corners (61/291) and cheek edges. **Tier 2 (Prompt 5):** add a `jaw` joint with skin weights (glTF skins are supported by gltfio) and rotate it from `jawOpen`; split beard into fixed upper / jaw-following lower part. **Tier 3 (optional, later):** drive a dynamic shell mesh from the 468 landmarks (needs the shell UV re-baked to the canonical face UV, i.e. new textures). |
| Head rotation | Pose matrix each frame, filtered, applied to the asset root. Large yaw: tracker confidence drops, hold-and-fade as the 2D engine does (250 ms / 200 ms is a starting point to tune). |
| Expressions affect the beard | `jawOpen`, `mouthSmileL/R`, `mouthFunnel`, `mouthPucker`, `cheekPuff` blendshape scores (52 available [V]) drive the jaw joint and later a few morph targets. Current assets have neither: **re-authoring required.** |
| Hair and face occlusion | Depth-only **head occluder** (face mesh + skull + neck + ear proxies), drawn first with colour writes off, hides hair/beard that is behind the head. Real hair that is *longer or fuller* than the virtual style will still show; hiding it needs segmentation (MediaPipe has a hair segmentation model [U: verify availability/licence]) and is optional for Prompt 5. Hands in front of the face are not occluded (no depth). |
| Jitter | 1-Euro filter per translation axis; quaternion filtering for rotation (slerp-based adaptive low-pass); landmark-level smoothing for blendshapes; hysteresis on face-lost. Port the logic of the existing Dart `OneEuroFilter` to Kotlin/Swift (do **not** run it in Dart: channel hops add latency). Measure RMS jitter on a held-still face. |
| Latency / extrapolation | Constant-velocity pose prediction to the next vsync in option A; none needed in B (frame and pose share a timestamp). |
| Camera/render synchronisation | Timestamp every frame with the sensor timestamp; the tracker returns that timestamp; the renderer pairs pose with frame (B) or predicts (A). Ring buffer of 2-3 frames max, drop-oldest. |
| Multi-face | Single face (`numFaces = 1`); simpler and cheaper. |

## 9. Offline and licensing considerations

| Item | Offline? | Licence / terms |
|---|---|---|
| MediaPipe Tasks (Android/iOS) | Yes: inference is local, model is a bundled asset. | Apache-2.0 [V repo + podspec]. The `.task` model file's own terms: [U] check before release. No cloud API. |
| Filament | Yes. | Apache-2.0 [V repo, POM, podspec]. |
| CameraX / AVFoundation | Yes. | Android SDK / Apple SDK terms. |
| Our GLBs/textures | Yes once cached. | Own work, procedural [D]. Blender (GPL) is only the tool; if counsel wants certainty, ask them about tool-output licensing. See `docs/LEGAL_REVIEW.md` for the existing review. |
| Snap Camera Kit (kept for now) | **No**: Lens content comes from Snap's servers. | Snap terms and consent prompt apply while it is shipped [D]. |
| Privacy | Face data stays on device in this design (no upload). | Update the privacy policy/store disclosures: camera use, on-device face processing. Not legal advice. |

No paid SDK, subscription or cloud API is introduced by this plan. `AR_SDK_EVALUATION.md` priced Banuba/DeepAR; they are not part of this approach.

## 10. Performance considerations

Everything here is a hypothesis to test. **No performance target is promised.**

- **Cost centres:** tracker inference (GPU delegate availability varies by device); frame upload (option B); overdraw from ~1,800 translucent double-sided cards at full-screen resolution; MSAA; texture memory (beards ~5 MB GPU each with mips).
- **Levers, in order:** lower analysis resolution; cap tracker rate independently of render rate; alpha-mask + alpha-to-coverage instead of blend; reduce card count / merge into fewer primitives; LOD per style; KTX2-compressed textures; render scale < 1.0 on weak devices; disable MSAA on a thermal/FPS trigger.
- **Duplicate work to avoid (existing issues the new path removes):** the 2D path copies each frame into Dart and runs ML Kit there; the new path never does. Never run the 2D tracker and the custom tracker together.
- **Benchmark plan (Prompt 3 harness, reused in 4 and 5):** devices: one low-end, one mid, one flagship Android and at least two iPhones (one older). Record per run: tracker ms/frame (p50/p95), render frame time (p50/p95/dropped), end-to-end latency (240 fps slow-motion or LED-flash method), jitter RMS on a still face, PSS/RSS memory after 5 min and after 20 filter switches, 10-minute thermal state and battery drop, cold-start-to-first-frame, APK/AAB and IPA size delta.
- **Proposed pass gates** (to be ratified with the first numbers, not claims): sustained ≥ 30 fps render on the mid-tier reference device; tracker keeps up or degrades gracefully; no unbounded memory growth across 20 switches; camera released on background (checked by the existing lifecycle tests plus a native check).

## 11. Dependencies and compatibility risks

| # | Risk | Detail | Mitigation / decision needed |
|---|---|---|---|
| R1 | **Android `minSdk` 24 vs MediaPipe 28** [V] | `tasks-vision` 1.4.0/1.5.0 require API 28; 1.0.0/1.2.3 require 24 (1.2.3 has a 32.6 MB core). Manifest merger will fail the build otherwise. | Options: (a) raise app minSdk to 28 (drops API 24-27 devices from the whole app); (b) keep 24, add `tools:overrideLibrary` and gate the engine on `Build.VERSION.SDK_INT >= 28` in `availability()` (engine only exists on 28+, 2D elsewhere) **recommended**; (c) pin 1.2.3 (older, larger). **Needs your decision before Prompt 2.** **(Phase 2: no answer was received, so option (b) was applied; it is easy to change. See section 15.)** |
| R2 | iOS Filament packaging | C++ only; CocoaPods pod stale (1.72.0 vs 1.82.0); simulator arm64 caveat | Vendor the release tarball; Obj-C++ shim; physical device only. **(Phase 3: the official podspec at tag v1.75.1 is used with its tarball; the Obj-C++ bridge was syntax-checked against the real headers. Not compiled or linked, no Xcode. See section 16.)** |
| R3 | iOS MediaPipe distribution | CocoaPods spec deprecated → SwiftPM; Flutter+SwiftPM for app-level deps [U] | Spike at the start of Prompt 2; fallback to pod 1.0.1. **(Phase 2: the pod 1.0.1 was used; its Objective-C headers were downloaded and checked. Not compiled, no Xcode. See section 15.)** |
| R4 | No Xcode, no devices here | Cannot compile iOS or benchmark anything | Need a Mac with Xcode + physical iPhone and an Android phone before Prompt 2 exit criteria can pass. |
| R5 | Two CameraX versions | Flutter camera plugin 1.6.0 vs Camera Kit 1.4.2 (Gradle picks 1.6.0 already) | Keep on 1.6.0; test Camera Kit after any change. |
| R6 | JDK | Default JDK 25 breaks Kotlin 2.2.20 [D/V] | Use Temurin 17 for every build. |
| R7 | Asset limits | Rigid assets, BLEND sorting, no skins/morphs, planar shell UV | Asset pipeline work (section 3), scheduled in Prompts 4-5. |
| R8 | Pose accuracy | Unknown assumed FOV and scale behaviour of the matrix | Measure in Prompt 2 with a checkerboard/ruler test and logged matrices. **(Phase 2: FOV, scale, layout and units are now known from the source. The ruler test on a real face is still not done.)** |
| R9 | Binary size | Camera Kit already added ~40 MB **(Phase 3 measured: Filament + the ten GLBs add about +20.0 MB to the arm64 release APK, now 125,968,497 bytes)** | Measure each addition; arm64-only splits/AAB; consider removing Camera Kit only after the custom engine passes device tests (later phase, not now). |
| R10 | Platform-view vs texture behaviour on odd devices | `SurfaceProducer` lifecycle (surface destroyed/recreated) | Handle callbacks; keep PlatformView fallback. **(Phase 3: a transparent TextureView platform view is used; surface destroy/recreate is handled and unit-tested on the Dart side, exercised on an emulator only.)** |
| R11 | Single-developer risk in native code | Two native renderers' glue (Kotlin, Obj-C++/Swift) | Keep the shared logic (pose filtering maths, alignment JSON, asset format) specified once and tested with golden vectors on both sides. |

## 12. Five-phase implementation roadmap

| Phase | Goal | Main work | Exit criteria (all on physical devices) | Depends on |
|---|---|---|---|---|
| **1** (this) | Audit and architecture | This document | Report reviewed; decisions R1, device/Xcode availability, option A/B stance recorded | none |
| **2** (done, partly validated: see section 15) | On-device MediaPipe tracking | Native `FaceTracker` + `PoseSolver` (Android Kotlin first, then iOS Swift); bundle `face_landmarker.task`; CameraX/AVFoundation capture; filtering (1-Euro, quaternion); **debug-only** landmark/axes overlay in Flutter; `ArSessionRegistry`; logging of tracker ms/frame, jitter, matrix semantics (scale, FOV) | Stable pose stream at logged fps/latency; matrix/scale/FOV semantics documented; camera released on background; Camera Kit and 2D unchanged | R1 decision; devices; Xcode for iOS |
| **3** (done on Android/emulator; iOS unbuilt: see section 16) | Filament rendering + GLB | Filament in a `Texture`; load one GLB via gltfio; alpha-mask/MSAA material tests; head-occluder test; **camera-background spike A vs B** with numbers; texture compression test; iOS Obj-C++ shim + Metal | A hair GLB renders at fixed pose on both platforms; spike report; size delta; render fps/memory baseline | Phase 2 pose format (renderer can start in parallel with fixed poses) |
| **4** | Working prototype | `CustomArEngine`/bridge/camera service, controller `customAr` backend, one hairstyle + one beard on a live face, per-asset alignment fitted in Blender, capture composite, lifecycle, fallback to 2D, tests | Live hair+beard follow rotation on Android and iOS; photo saved with the look; only one camera session; no leaks over 20 switches | 2 + 3 |
| **5** | Scale up and ship-readiness | Auto-alignment pipeline (Blender script emits `alignment.json`), runtime GLB variants (masked cards, compressed textures, LODs), jaw-joint beards, remaining 8 styles, catalogue provider + migration + GLB upload + admin UI, Explore integration, optimisation, full Android/iOS test matrix; then a separate decision on removing Camera Kit | All ten looks pass the device matrix; budgets met; staging migration rehearsed | 4 |

Phases 2 and 3 can overlap on Android (renderer with a recorded or synthetic pose) but the integration point (pose format, camera intrinsics) must be frozen first.

## 13. Files likely to be modified in future phases

| Phase | Files |
|---|---|
| 2 | `mobile/android/app/build.gradle.kts` (dependency, minSdk handling, abiFilters), `AndroidManifest.xml`, `android/app/src/main/kotlin/.../customar/*` (new), `MainActivity.kt` (register plugin), `mobile/assets/` (model), `pubspec.yaml` (asset line), `ios/Runner/*.swift` (new), `ios/Podfile`/SwiftPM config, `Info.plist` (unchanged unless needed), `lib/features/camera/data/custom_ar_bridge.dart` (new) |
| 3 | `android/app/build.gradle.kts` (Filament), `customar/FilamentRenderer.kt`, `ios/Runner/FilamentBridge.{h,mm}`, materials (`.mat` → `.filamat`) under a new `mobile/android/app/src/main/assets`/iOS bundle, `lens_studio/blender/` (new export script; existing generator untouched) |
| 4 | `camera/data/custom_ar_camera_service.dart`, `camera/ar/custom_ar_engine.dart`, `camera/application/camera_controller.dart` and `camera_state.dart` (backend table), `camera/presentation/camera_screen.dart`, `filters/domain/explore_filter.dart`, `filters/presentation/filter_browser.dart`, `core/errors/*` + `l10n/*.arb` (new messages), tests under `mobile/test/camera/` |
| 5 | `supabase/migrations/` (new, with rollback), `backend/app/schemas/catalog.py`, `services/admin_catalog.py`, `endpoints/admin/catalog.py` (GLB endpoint), `backend/tests/`, `admin/src/components/` (3D upload), `filters/application/explore_providers.dart`, `docs/` updates |

Not to be touched in any phase without a separate decision: Camera Kit credentials/Lens Groups, `snap.properties`, the 2D engine files, `lens_studio/assets/*.glb`.

## 14. Estimated technical complexity and blockers

Relative sizes (S/M/L/XL), not calendar time; no estimate is meaningful until the devices/Xcode exist.

| Work item | Size | Main uncertainty |
|---|---|---|
| Android MediaPipe tracking + pose + filtering | M | minSdk decision; pose scale/FOV semantics |
| Android Filament in Flutter texture + GLB | L | Surface lifecycle; material setup for hair |
| Camera-as-Filament-texture (option B) | L | Upload cost vs AHardwareBuffer path |
| Hair alignment + occluder | M | Per-asset fitting; ear/neck occluder shape |
| Beard Tier 1 (rigid) | S | Fit on real jaws |
| Beard Tier 2 (jaw joint) | M-L | Asset re-authoring in Blender; weights |
| Beard Tier 3 (landmark-driven shell) | XL | New texture baking; optional |
| iOS tracking (Swift + MediaPipe) | M | SwiftPM-in-Flutter |
| iOS Filament (Obj-C++ shim, Metal, CVPixelBuffer) | XL | Largest single risk; no local Xcode |
| Flutter integration (bridge, engine, controller table) | M | Regressions in the existing backends (covered by existing 600+ tests) |
| Catalogue + admin + migration | M | Additive, pattern exists |
| Optimisation + device matrix | L | Needs the devices |

**Blockers right now:** (1) minSdk decision R1; (2) no physical Android phone and no iPhone available to this environment; (3) no Xcode on this machine; (4) separate iOS Snap token never supplied (only matters if Camera Kit on iOS is ever wanted; not needed for this plan); (5) the `.task` model terms and the Filament-on-iOS packaging details need confirmation in Phases 2-3.

---

## Appendix A. Commands run (all read-only)

File reads and `grep`/`find`/`ls`; `flutter --version`, `flutter analyze --no-pub`; `java -version`, `xcodebuild -version`, `adb devices`, `which blender pod adb`; a stdlib Python GLB inspector in the scratchpad (not in the repo); `curl` to Maven Central, Google Maven, CocoaPods trunk, GitHub API/raw and pub.dev for version/size/licence/manifest metadata; downloaded AARs and the canonical face OBJ into the session scratchpad only. `git status` was clean after. `snap.properties` and `key.properties` were not opened.

## Appendix B. Sources

- MediaPipe Face Landmarker docs: https://ai.google.dev/edge/mediapipe/solutions/vision/face_landmarker (outputs: 478 landmarks, 52 blendshapes, 4×4 matrices); iOS guide https://ai.google.dev/edge/mediapipe/solutions/vision/face_landmarker/ios
- `com.google.mediapipe:tasks-vision` / `tasks-core`: https://dl.google.com/dl/android/maven2/com/google/mediapipe/tasks-vision/maven-metadata.xml (AAR manifests inspected for `minSdkVersion`)
- CocoaPods trunk `MediaPipeTasksVision` 1.0.1 (podspec: iOS 15.0, deprecated) and `Filament` (latest on trunk 1.72.0): https://trunk.cocoapods.org/api/v1/pods/MediaPipeTasksVision
- MediaPipe canonical face model: https://github.com/google-ai-edge/mediapipe (`mediapipe/modules/face_geometry/data/canonical_face_model.obj`, `protos/face_geometry.proto`)
- Filament releases/licence/headers (`SwapChain.h`, `Stream.h`, `Texture.h`, gltfio README, `RELEASE_NOTES.md`): https://github.com/google/filament ; Maven Central `com.google.android.filament`
- CameraX versions: https://dl.google.com/dl/android/maven2/androidx/camera/camera-core/maven-metadata.xml
- pub.dev API for `thermion_flutter`, `flutter_scene`, `google_mlkit_face_mesh_detection`; ML Kit Face Mesh page https://developers.google.com/ml-kit/vision/face-mesh-detection (beta, no SLA)
- Project docs: `docs/SNAP_CAMERA_KIT_INTEGRATION.md`, `docs/EXPLORE_UNIFIED_LIBRARY.md`, `docs/FILTER_AUTOPLACEMENT.md`, `docs/AR_SDK_EVALUATION.md`, `lens_studio/README.md`

---

## 15. Phase 2 outcome (2026-12-21): MediaPipe face tracking

Full detail, schema, tests and measurements: [`MEDIAPIPE_FACE_TRACKING.md`](MEDIAPIPE_FACE_TRACKING.md). Summary of what changed
against this audit:

**Unknowns resolved (from MediaPipe's source, not from a device)**

| Question in this audit | Answer |
|---|---|
| Does the pose matrix include scale? (sections 8, R8) | Yes: uniform scale + rotation + translation, last row `[0 0 0 1]`. |
| Layout | Packed column-major; native code auto-detects row-major from the last row/column and normalises to column-major. |
| Units / space | Canonical face in **centimetres** into a right-handed OpenGL-style camera space (+X right, +Y up, camera looks down -Z). |
| Assumed camera | **63 degree vertical FOV**, near 1 cm, far 100 m, top-left origin. The renderer must use the same FOV for the matrix to line up with the preview. |
| Face confidence | None in the Face Landmarker result; the field is `null`. |
| Output size | 478 landmarks (468 + 10 iris), 52 blendshapes. |

**Decisions taken without an answer from you**

- **R1 (minSdk):** option (b): `minSdk` stays 24, `tools:overrideLibrary` for the two MediaPipe artifacts, runtime gate on
  API 28. MediaPipe 1.5.0 is used.
- **R3 (iOS MediaPipe):** the deprecated CocoaPods pod 1.0.1 (Objective-C API), because its headers could be verified.
  SwiftPM (Swift API, swift-tools 6.2) is the successor and would need a rewrite.
- Camera ownership: native `ArSessionRegistry` (Camera Kit versus face tracking).
- CPU delegate by default, GPU opt-in with CPU fallback (no device benchmark yet).

**New finding that affects the plan:** the AAR's consumer rules are not enough for the Face Landmarker under R8. A release
build fails with `model_failed` until `mobile/android/app/proguard-rules.pro` keeps `com.google.mediapipe.**`, the
protobuf-lite message fields and Flogger. Phase 3 (Filament) will need its own keep rules and a release-mode smoke test;
treat "works in debug" as insufficient from here on.

**Measured binary size:** release arm64 split APK 79,516,939 bytes before, 105,960,595 bytes (+26.4 MB, about +33 percent) now (see the other document).

**Still open from this audit (needs a device or Xcode):** R4 (no devices, no Xcode: iOS not compiled; no performance number
on a phone; no real-face validation), the `.task` model licence (R-licensing, section 9: **still unverified**), the
physical ruler/FOV pose test, tuning of every smoothing constant, Camera Kit regression on a device after the Gradle,
manifest and R8 changes.

**Files changed or added in Phase 2:** see section 1 of `MEDIAPIPE_FACE_TRACKING.md`.

---

## 16. Phase 3 outcome (2026-12-21): Filament 3D renderer

Full detail, channel contract, tests and measurements: [`FILAMENT_3D_RENDERER.md`](FILAMENT_3D_RENDERER.md). Against this audit:

**Decisions taken without an answer from you**

- **Filament 1.75.1, not 1.82.0.** Every AAR from 1.76.0 to 1.82.0 needs `compileSdk` 37; AGP 8.11.1 supports 36. iOS uses the same
  version (official podspec at tag `v1.75.1`; the CocoaPods trunk copy stops at 1.72.0, so R2's "stale pod" holds).
- **Overlay architecture instead of option A/B.** The renderer draws on a transparent platform view above the Phase 2 preview and owns
  no camera. The "camera-background spike A vs B with numbers" in the Phase 3 roadmap row was **not done**; there are no spike numbers.
  Alignment with the preview's `FILL_CENTER` crop is left to Phase 4.
- **`gltfio-android` (full)**, ten GLB copies bundled as assets (about 16.2 MB; the originals under `lens_studio/assets` are untouched).
- Dev screen behind `--dart-define=AR_RENDERER_DEBUG=true`; nothing in the customer Admin Panel.

**Findings that affect the plan**

- Filament 1.75.1 has a cancelled-async-load counter bug (loads hang after a cancelled load); worked around by recreating the
  `ResourceLoader`. Found only because of a rapid-switching stress test; keep that test in any future upgrade.
- R8 needed no extra keep rules for Filament (verified by running the release build).
- The bundled GLBs all render under the ubershader path; hair is very dark and beards are single alpha-blended shells, so the Phase 4
  alignment work should expect sorting and visibility tuning.

**Measured:** release arm64 APK 125,968,497 bytes (+20.0 MB over Phase 2). Emulator-only draw/memory numbers are in the other document;
they are **not** device benchmarks.

**Still open (needs a device or Xcode):** iOS compile/link/run (R4), any real-device fps/memory/thermal figure, real-face pose
alignment (Phase 4), Camera Kit regression on a device, the `face_landmarker.task` licence.

---

## 17. Phase 4 outcome (2026-12-22): live 3D hair and beard prototype

Full detail, algorithms, coordinate mapping, results and limits: [`CUSTOM_AR_PROTOTYPE.md`](CUSTOM_AR_PROTOTYPE.md). Against this audit:

- **Done (Android, emulator-verified only):** "Classic Short – 3D Hairstyle" and "Short Boxed Beard – 3D Beard" run in the live camera as a
  third backend (`CameraBackend.custom3d`, opt-in chip "3D (prototype)"), with auto-fit from MediaPipe landmarks/pose, depth-only occluders,
  a jaw-open morph for the beard (derived GLB; originals untouched), in-process tracker-to-renderer hand-off, and photo capture of the
  real composite. Camera Kit stays the default; the 2D engine and Lenses are unchanged.
- **Phase 2 defect found and fixed:** passing `rotationDegrees` to MediaPipe returned landmarks/pose turned ~90 degrees against the upright frame.
  The app now rotates frames itself. Phase 2's synthetic tests could not have caught it; the earlier "no real-face check" caveat was right to flag it.
- **Resolved from section 16:** alignment with the `FILL_CENTER` crop (visible-FOV correction in `FaceFit`). Still no spike A/B numbers.
- **Measured:** 70 Kotlin tests pass; Flutter 879 pass, 17 skipped, 1 pre-existing broken file (`widget_test.dart`); release arm64 APK 128,680,993 B.
  Emulator-only timings are not benchmarks.
- **Not done / open:** every physical-device item (fps, latency, memory, thermal, live head motion, loss/reacquire, open mouth), front-camera
  mirroring evidence, iOS (no Xcode; Swift port of `FaceFit` and the slot/composite bridge still missing), localisation of the chip text,
  higher-resolution capture, hair art quality, the `face_landmarker.task` licence.
