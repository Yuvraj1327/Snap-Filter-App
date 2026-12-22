# Filament 3D renderer: Phase 3 of the custom AR engine

_Written 2026-12-21. Scope of this phase: **a native real-time 3D renderer that loads the ten bundled GLBs and draws them over
the existing live camera preview, plus a dev-only debug screen.** There is no hairstyle/beard alignment (Phase 4), no
150-filter catalogue and no Admin Panel change. Nothing was committed._

## 0. Honest status (read this first)

| Area | Status | Evidence |
|---|---|---|
| Android renderer (Filament 1.75.1 + gltfio, own GL thread, transparent overlay, PBR + lights, load/switch/show/hide/transform/dispose) | **Implemented and run end to end** on the Android emulator (release build, R8 on): all 10 GLBs load and render, 30 rapid model switches, race tests, camera-mode composite. | Section 8 |
| Android on a **physical device** | **Not tested. No device exists here.** No fps/latency/thermal/battery figure on a phone is claimed. The emulator uses software GL (0.5 to 2 draw fps), so its timings are NOT benchmarks. | Section 9 |
| iOS (Metal) | **Written, never compiled or linked.** Only the Xcode Command Line Tools exist here (no Xcode, no iOS SDK). What *was* checked: pure-Swift logic runs in host tests (93 checks); the Objective-C++ bridge passes `clang++ -fsyntax-only -Wall -Wextra` against the real Filament 1.75.1 headers; `swiftc -parse` on the Swift files; `plutil -lint` on the project file. `pod install`, header search paths under `use_frameworks!`, linking and the Metal path are **unverified**. | Section 5 |
| Live-face alignment | **Not done (Phase 4).** The renderer accepts a head pose and applies it raw; nothing has been checked against a real face (the emulator scene has none). | Section 7 |
| Camera Kit (23 lenses), 2D engine, Admin, backend, photo capture | Not modified in behaviour. Unit/widget suites pass; **no on-device Camera Kit regression run** (no device, no Snap session). | Section 10 |
| Model licence of `face_landmarker.task` | Still **unverified** (Phase 2 item). | Phase 2 doc |

## 1. Versions, licences, requirements

| Component | Version | Licence | Why |
|---|---|---|---|
| `com.google.android.filament:filament-android` | **1.75.1** | Apache-2.0 | see below |
| `com.google.android.filament:gltfio-android` (full, not `-lite`) | **1.75.1** | Apache-2.0 | ubershader material provider + stb texture decoding |
| iOS pod `Filament/gltfio_core` | **1.75.1** (official podspec at tag `v1.75.1`, tarball `filament-v1.75.1-ios.tgz`, sha256 `afdfdccf…4ade3`) | Apache-2.0 | same version as Android |

**Why not the latest (1.82.0, published 2026-12-14).** Every Filament AAR from 1.76.0 to 1.82.0 declares `minCompileSdk=37`.
This project's Android Gradle Plugin (8.11.1) supports at most compileSdk 36, so `checkDebugAarMetadata` fails. 1.75.1 is the
newest release with `minCompileSdk=1`. Upgrading means upgrading AGP/Gradle, which is unrelated to this task. The CocoaPods
trunk copy of Filament stops at 1.72.0, so iOS uses the podspec from the GitHub tag instead (still the official one).

No paid SDK, no cloud service, no network access at runtime. The GLBs are bundled assets.

Requirements: Android minSdk 24 (unchanged), OpenGL ES 3.0 or newer (`availability` reports `available:false` otherwise).
iOS: Metal.

## 2. Architecture

```
Flutter UI (Riverpod)                       existing Phase 2 face tracking
 ArRendererController                        (native session OWNS the camera + tracker)
   |  MethodChannel / EventChannel                         |
   v                                                       v
 FilamentRendererPlugin  ---- transparent platform view stacked ABOVE the FaceTrackingPreview
   |  asset read (IO executor) -> GlbValidator -> direct ByteBuffer
   v
 FilamentRenderer  (HandlerThread "customar-filament" + Choreographer: EVERY Filament call runs here)
   Engine, Renderer, Scene, View, Camera, SwapChain, gltfio AssetLoader + ResourceLoader + ubershader provider
```

Key decisions:

- **Transparent overlay, not a Filament camera stream.** The renderer owns **no camera**. It is a second platform view drawn
  above the Phase 2 preview, so there is still exactly one camera session (the Phase 2 one) and Camera Kit's mutual exclusion
  (`ArSessionRegistry`) is untouched. The Phase 1 "option A vs B background spike" was **not performed**; no numbers for it exist.
- **Threading.** The Flutter UI thread never calls Filament. All rendering, model parsing and GPU upload run on the dedicated
  render thread. File reads run on a single IO executor. Results are posted back to the main thread.
- **Android surface:** non-opaque `TextureView` + Filament `UiHelper`; `detachSurface` waits (up to 1.5 s) until the SwapChain is
  destroyed so a recreated surface never races the old one.
- **Mirroring:** the renderer always draws un-mirrored; when the front camera is mirrored the whole overlay view is flipped
  (`scaleX = -1`), matching how Phase 2 reports `mirrored` with un-mirrored coordinates.
- **Camera:** 63 degree vertical FOV (same assumption as the MediaPipe matrix), near 0.02 m, far 20 m. `configure{fovY}` can change it.
- **Matrix order and units:** `model = headPose x adjust x pivot`, metres, column-major. `pivot` is an optional
  translate(-bounding-box-centre) ("pivot at centre"). The MediaPipe pose is in centimetres; only its translation is divided by 100
  (the rotation/scale part is dimensionless). `adjust` is the dev TRS control. In "neutral preview" mode `adjust` places the model
  at z = -0.5 m in front of the camera.
- **Only the latest pose is used.** Pose and adjust sit in atomic slots and are applied once per frame, so a slow frame never
  builds a queue.
- **Lighting / materials:** one directional light (60 000 lux) plus a 3-band spherical-harmonics ambient (IBL intensity 20 000);
  linear tone mapping; FXAA + 4x MSAA; TRANSLUCENT blend mode; the view clears to transparent. Materials come from the ubershader
  provider (the GLBs use `BLEND` with double-sided hair cards, `KHR_materials_specular` is read but not required).
- **No reflections/IBL texture** is bundled (kept the size down); hair looks matte. Revisit in Phase 4/5.

## 3. Channel contract (schema 1)

MethodChannel `com.newlooks.hairbeard/customar/renderer`:

| Method | Arguments | Result / errors |
|---|---|---|
| `availability` | none | `{available, reason?, glEsVersion, filamentVersion, platform}` |
| `loadModel` | `{id, asset \| file, recenter}` | `{id, loadMs, readMs, parseMs, entities, renderables, center, halfExtent}`; errors `renderer_not_ready`, `model_missing`, `model_invalid`, `model_too_large`, `model_load_failed`, `model_load_timeout`, `superseded`, `bad_arguments` |
| `unloadModel`, `setVisible`, `setActive`, `setMirrored`, `setRecenter` | simple values | ok |
| `setTransform` | `{matrix}` 16 doubles, metres | ok; `invalid_transform` |
| `setHeadPose` | `{matrix?, units: cm \| m, confidence?, timestampMs}` | ok |
| `configure` | `{fovY?, lightIntensity?}` | ok |

EventChannel `.../renderer/events`: `ready`, `stats`, `error`. Platform view type `com.newlooks.hairbeard/customar_renderer_surface`.

**MediaPipe to Filament transform interface (for Phase 4)** is `HeadPoseInput` in
`lib/features/custom_ar/renderer/domain/ar_transform.dart`: face matrix (cm), head transform (metres), head position, head
rotation (quaternion), confidence (always `null` today: the Face Landmarker gives none), timestamp, `mirrored`, `smoothed`.
`HeadPoseInput.fromFrame` returns null when no face is visible or the matrix is invalid. Final placement maths (per-asset
offset, scale from face width, occlusion) are deliberately **not** implemented.

## 4. GLB loading pipeline and inspection of the ten models

1. **Dart first:** `GlbInspector` (pure Dart) parses the header, JSON chunk and PNG sizes. A missing or corrupt asset is rejected
   here and never reaches native code.
2. **Native read + validate:** `GlbValidator` checks magic, version 2, declared length <= file size, first chunk is JSON, max 64 MB
   (allow-listed keys: prefix `assets/models/`, no `..`, `.glb`/`.gltf`; `file` sources must be inside the app's files/cache dir).
3. **Render thread:** `createAsset` (parse) then `asyncBeginLoad`; textures decode and upload progressively via
   `asyncUpdateLoad` pumped once per frame; 30 s timeout; the source buffer is held until `releaseSourceData` after the load completes.
4. Latest-wins: a newer `loadModel` cancels the older one (`superseded`).

The ten models (`lens_studio/assets/<id>/<id>.glb`, **not regenerated**; byte-identical copies in `mobile/assets/models/3d/`,
declared in `pubspec.yaml`): glTF 2.0 from Blender I/O v5.3.43, metres, Y-up, 1.1 to 3.0 MB each (about 16.2 MB total), all
materials `BLEND`, hair cards double-sided, 1 or 2 meshes, POSITION/NORMAL/TEXCOORD_0, no skins, no animations, embedded PNG
textures (hair cap 8x8, strands 256x512, beard shell 1024x1024). Hair vertex counts 26 to 29 k; beards around 22 k.

## 5. Platform integration

### Android
`mobile/android/app/build.gradle.kts` (`filamentVersion = "1.75.1"`), `MainActivity.kt` registers `FilamentRendererPlugin`, the
Kotlin sources are under `.../customar/render/` (`FilamentRenderer`, `FilamentOverlayView`, `FilamentRendererPlugin`,
`RenderMath`, `GlbValidator`, `RenderStats`, `ModelSources`). **R8 accepted Filament with no extra keep rules** in the release
build (verified by running the release build on the emulator, not just by building it).

### iOS (unverified, see section 0)
`Podfile` adds `pod 'Filament/gltfio_core', :podspec => '.../v1.75.1/ios/CocoaPods/Filament.podspec'`. Swift: `FilamentRenderer.swift`
(CAMetalLayer view, serial queue + CADisplayLink), `FilamentRendererPlugin.swift` (same contract). `FilamentRenderBridge.h/.mm` is
the Objective-C++ shim to the Filament C++ API (the header contains no C++). `RenderCore.swift` holds the pure logic that the host
tests compile. `project.pbxproj` was edited by hand (4 build files, 5 file refs, a `Render` group, `CLANG_CXX_LANGUAGE_STANDARD = c++17`,
`HEADER_SEARCH_PATHS` for the Filament include dir). Symbols were confirmed present with `nm` in the arm64 static libraries
(`createUbershaderProvider`, `createStbProvider`, `_UBERARCHIVE_PACKAGE`, `Engine::Builder::build`, Metal backend).
**Blocker:** without Xcode nothing can be built, signed or run; a Mac with Xcode and an iPhone are required before iOS can be
called done.

## 6. Lifecycle and error handling

- Camera: Dart state decides the mode. Camera mode starts the existing Phase 2 face-tracking controller; neutral mode shows a grey
  gradient backdrop (dark hair is invisible on black) and no camera.
- App paused/hidden: stop the camera and `setActive(false)` (render loop stops); resumed: reverse. Surface destroyed: SwapChain
  destroyed first, then recreated on the new surface; a second `ready` event makes Dart restore mirror, pivot, transform,
  visibility and reload the current model.
- Leaving the screen: view disposal stops the loop and tears Filament down in reverse creation order, blocking until done.
  Only one overlay view is active; a new one disposes the old.
- Errors: every failure maps to a code in section 3; the debug screen shows a bounded list (last 20).

## 7. Debug screen (dev only)

`--dart-define=AR_RENDERER_DEBUG=true`; route `/dev/ar-renderer`; Settings > Developer > "3D renderer (dev)". It shows the live
camera (toggle), the 10 models as chips, visible / pivot-at-centre / follow-head-pose / reset, x/y/z/yaw/pitch/roll/scale sliders,
and an info panel (renderer + backend, draw fps, CPU ms per frame, heap, load/read/parse ms, GLB info, errors). **No alignment
setting exists in the customer Admin Panel.** "Follow head pose (raw, unaligned)" applies the Phase 2 pose with no offsets; it
exists to prove the data path only.

## 8. Tests and build results (this machine, 2026-12-21)

| Check | Result |
|---|---|
| `flutter analyze` | 2 issues, **both pre-existing** (`lib/routing/app_router.dart:1` unnecessary_import; `test/widget_test.dart:16` references a class `MyApp` that no longer exists) |
| `flutter test` (whole project) | **842 passed, 17 skipped, 1 failed to load**: the stale `test/widget_test.dart` (pre-existing, same cause as above) |
| of which Phase 3 (`test/custom_ar/renderer`) | transforms, pure-Dart GLB inspector over the 10 real GLBs, channel repository, controller (switching, races, missing/corrupt assets, restore after surface recreation), debug screen widget tests: all pass |
| Kotlin unit tests (`./gradlew :app:testDebugUnitTest`, JDK 17) | **44 tests, 0 failures** (20 Phase 2 + 24 new: matrix maths, GLB validator incl. the 10 real GLBs, stats, asset-source rules) |
| Swift host tests (`ios/CustomArTests/run_tests.sh`) | Phase 2: 462 checks, 0 failures. Phase 3: **93 checks, 0 failures** |
| Android debug APK (`flutter build apk --debug --target-platform android-arm64`) | built, 336,683,715 bytes |
| Android release arm64 split APK (R8 on, real `main.dart`) | built, **125,968,497 bytes** (Phase 2 end: 105,960,595; Phase 3 adds **about +20.0 MB**: about 16.2 MB of GLBs plus the Filament/gltfio native libraries) |
| iOS | not built (no Xcode); see section 5 for the partial checks |

**Emulator runs** (Pixel_7a AVD, API 34 arm64, `-gpu auto` = software GL; release build with a temporary probe entrypoint that was deleted afterwards):

- Filament engine: OpenGL, FEATURE_LEVEL_1 on the emulator, surface 1080x2337.
- All 10 models load and render (screenshots reviewed; hair appears as dark brown/black strands, beards as shells; `light_stubble` is a
  grey speckle shell). Native load times (first run, emulator, not representative): 18 to 1053 ms (read 6 to 54 ms, parse 0.8 to 96 ms).
- Visibility toggle and a transformed model confirmed visually.
- **6 race tests** (switching model while the previous one is still loading): all ended on the last requested model with no error.
- **30 rapid switches** in 3.2 s: no error, correct final model, a normal load afterwards succeeded.
- Memory (dumpsys): native heap about 91 MB with nothing loaded (also after the 30-switch stress, i.e. no growth), 112 to 125 MB with a
  model loaded; total PSS 164 to 235 MB. Emulator figures only.
- Draw rate 0.5 to 2 fps on the emulator (software rendering of 26 to 29 k-vertex double-sided alpha-blended meshes at 1080x2337):
  **this says nothing about a real GPU.**
- Camera mode: the transparent overlay composites over the emulator's live virtual-scene camera feed with the single Phase 2 session
  (tracking stays `searching`, the scene has no face).
- Emulator-only GL warnings seen in logcat: `glTexStorage3D height > max_3d_texture_size`, framebuffer incomplete, FEATURE_LEVEL_1 GLES 3.0
  (the emulator's GL translator); not confirmed to occur on real devices.

## 9. Memory, performance, size: what is and is not known

Known: APK +20.0 MB (arm64 release); native heap about 91 MB idle and 112 to 125 MB per loaded model in the emulator; no leak across
30 loads/unloads (heap back to the idle level). **Unknown:** fps, frame time, GPU memory, thermals and battery on any real phone.
Likely contributors to measure on a device: 4x MSAA and double-sided BLEND hair cards (overdraw and sorting). The 1024x1024 beard
shell textures are decoded to RGBA (about 4 MB each) while loading.

## 10. Compatibility

Camera Kit (23 demo Lenses), MediaPipe, the 2D engine, Admin, backend and photo capture were not removed or modified in behaviour.
Changes outside the new code: `MainActivity.kt` (one plugin registration), `build.gradle.kts` (Filament dependencies),
`pubspec.yaml` (model asset folder), `app_routes.dart`/`app_router.dart` (flag-gated dev route), `settings_screen.dart` (dev tile
shown if either debug flag is on), iOS `Podfile`/bridging header/`AppDelegate`/`project.pbxproj`. The existing suites that cover
those areas pass. **Not run: Camera Kit on a device.**

## 11. A real upstream bug found, and the workaround

Filament 1.75.1 `StbProvider::cancelDecoding()` marks cancelled textures as popped **without counting them**. After any cancelled
async load, `asyncGetLoadProgress()` (popped / pushed, cumulative per provider) can never reach 1.0, so every later load hangs until
the timeout (symptom: `model_load_timeout` after rapid switching). Workaround (Android `resetResourceLoader`, iOS bridge
`-createResourceLoader`): after `asyncCancelLoad` + `destroyAsset`, destroy and recreate the `ResourceLoader`.
**A bug in that workaround was also found and fixed during the same test:** `loadModel` had read the `ResourceLoader` before calling
`cancelPending`, which recreates it, so `asyncBeginLoad` ran on a destroyed native object (SIGSEGV on the render thread during the
30-switch stress). The loader is now read after the cancel. The stress run passes after the fix.

## 12. Limitations and what Phase 4 must decide

- iOS is unbuilt and unrun. Physical Android and iPhone testing are required before any performance claim.
- The overlay is not yet aligned with the camera preview's `FILL_CENTER` crop; Phase 4 must map the MediaPipe camera space onto what
  the user actually sees (crop, aspect ratio, rotation, mirroring).
- No real-face validation of the pose pipeline (no face in the emulator scene). Pose confidence is `null` (MediaPipe provides none).
- Models are prototype quality: all `BLEND` materials (sorting artefacts possible), no head occluder, no reflections, dark textures.
- 1.75.1 is pinned because of compileSdk 37; revisit when AGP/Gradle are upgraded.
- `gltfio-android` (full) was chosen over `-lite` for the ubershader and stb texture decoding; `gltfio-android-lite` has no 1.82 artifact, and a lite build at 1.75.1 was not evaluated.
- The overlay duplicates a little of the preview's lifecycle handling; a shared texture would be tighter but would need a second
  copy of the camera frames (rejected for now).

## 13. Phase 4 addendum (2026-12-22): slots and automatic fit

The renderer now has three slots (`main`, `hair`, `beard`). `loadModel`/`unloadModel`/`setVisible` take a `slot`; a fitted slot also
receives fit parameters (offset, scale, adapt flags, occluder ellipsoids, jaw morph) from `assets/models/3d/fit.json` and is placed every
frame from the tracker's `TrackingSample` (handed over in-process through `ArTrackingBus`, not through Dart) via `FaceFit`. New calls:
`captureComposite` (camera + overlay JPEG) and `setDebug`. Depth-only occluders are generated GLBs loaded through gltfio and then
`setColorWrite(false)`/`setDepthWrite(true)`; no custom material (and no `matc`) is involved. The "ten bundled models" invariant is unchanged.
The iOS sources were **not** extended for slots/fit/composite. See `CUSTOM_AR_PROTOTYPE.md`.
