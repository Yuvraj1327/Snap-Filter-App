# Custom 3D AR Prototype: Classic Short (hair) and Short Boxed Beard (Phase 4)

_Written 2026-12-22. Phase 4 of 5. Nothing is committed._

## 0. Honest status (read this first)

| Item | Status |
|---|---|
| Two filters wired end to end in the live camera (Android) | **Implemented.** "Classic Short – 3D Hairstyle" and "Short Boxed Beard – 3D Beard", under a separate "3D (prototype)" source in the existing filter browser. |
| Real MediaPipe tracking driving Filament | **Verified on an Android emulator only**, with a *photographed* face fed through the emulator's virtual-scene back camera. Hair and beard land on the head/jaw and follow the tracked pose. |
| Physical Android device | **Not tested. No device exists here.** No sign-off on FPS, latency, thermals, battery or tracking quality on a real phone, and **no real-face, moving-head test of any kind**. |
| Front camera (mirroring of overlay and saved photo) | **Not verified.** The emulator's front camera is a synthetic pattern with no face; my attempt to check mirroring with a static model did not produce evidence. Mirroring is implemented and unit-tested only. |
| Mouth-opening beard jaw morph | **Implemented and shown to work in Blender and in the asset tests. Not seen working live** (no open-mouth sample on the emulator; jaw weight only reached 0.02 to 0.07). |
| Performance (30 FPS target) | **Not measured on a device.** Emulator figures (software GL, 0.5 to 2 fps) are listed in section 9 and are *not* benchmarks. |
| iOS | **Not implemented for Phase 4.** Phase 3 iOS code was never compiled (no Xcode). Details in section 11. |
| Photo capture | Implemented (camera + 3D composite). Verified on the emulator back camera; **front camera unverified**. |

**Do not read this prototype as "working on phones".** It is a prototype that runs, tracks and renders on an emulator.
Physical-device testing is required for sign-off.

## 1. Phase 2/3 verification, and a real bug found

Phase 2/3 were re-checked by running them (not by reading the reports). Everything in their docs that was checked held, **except one
real Phase 2 bug, fixed here**:

- **Rotation bug.** Phase 2 gave MediaPipe `ImageProcessingOptions.rotationDegrees`. In practice the returned landmarks and pose
  matrix were in a frame turned ~90 degrees from the upright image (mesh centred on the face but rotated; roll ~85 degrees; a vertical
  oval; visually a "false face" on the collar). Phase 2 tests were synthetic and could not see it. **Fix:** the app now rotates the
  frame itself (`UprightFrame.kt`, `FaceTrackingSession.toUpright`, into a recycled bitmap) and calls `detectAsync(upright, 0)`.
  After the fix on the same input: roll -4, yaw 0 to 2, mesh aligned to the face. Covered by `UprightFrameTest`.
- One camera session, one tracking engine: confirmed. The custom backend reuses the Phase 2 session and the Phase 3 renderer; no
  second camera is ever opened (tested: switching backends closes one provider before opening the other).

## 2. Selected models (inspected, not regenerated)

Both are the existing Blender GLBs, unchanged. `mobile/assets/models/3d/` still holds exactly the ten originals, byte-identical.

| | `classic_short.glb` | `short_boxed_beard.glb` |
|---|---|---|
| Size | 1.1 MB | 2.8 MB |
| Format | glTF 2.0 (Blender I/O), metres, Y-up | same |
| Materials | `BLEND`, hair cards double-sided | single alpha-blended shell (1024 px texture) |
| Rig | none (no skin, no animation, no morph targets) | none |
| Verdict | usable as a rigid cap, see limits | usable as a rigid shell; **cannot deform** |

Their reference is the generator's fixed ellipsoid "skull" (`lens_studio/blender/generate_filters.py`), not a real face.

**Derived beard.** Because the original has no morph targets, `lens_studio/tools/add_jaw_morph.py` (stdlib, deterministic) writes
`mobile/assets/models/derived/short_boxed_beard_jaw.glb`: the same mesh plus one `jawOpen` morph target that lowers the vertices below
the mouth. The original stays untouched; the derived copy is a separate folder (a Phase 3 test requires exactly ten GLBs in `3d/`).
`fit.json` points the beard at the derived file and records the original as `sourceAsset`.

## 3. MediaPipe to Filament coordinate mapping

MediaPipe's facial transformation matrix maps the canonical face (cm) into an OpenGL-style camera space (+X right, +Y up, camera looks
down -Z), assuming a 63 degree vertical FOV. It is column-major, in the upright un-mirrored image.

```
p_cam[m] = 0.01 * M_face * ( o + S_user * ( 100 * k * p_model[m] ) )
```

- `M_face`: the smoothed pose matrix (Phase 2 One Euro filter, quaternion rotation with sign continuity).
- `o`: per-model offset of the model origin in the canonical frame, from `fit.json` (hair `(0, 2.7, -4.2)` cm, beard `(0, 2.45, -3.9)` cm).
  Found by fitting the reference ellipsoids to MediaPipe's canonical mesh (`lens_studio/tools/canonical_fit.py`) and checked by
  `fit_preview.py` renders in Blender.
- `k`: `modelScale` (1.0 for both; the models are in metres, canonical units are cm).
- `S_user`: per-user width/chin correction, see below.
- Filament's camera is built from the same 63 degree FOV **corrected for the preview's cover crop**: the Phase 2 preview is
  `FILL_CENTER`, so the visible field of view is smaller than the sensor's in one axis. `FaceFit.visibleVfovDeg` accounts for that.
- Front camera: the overlay view is flipped with `scaleX = -1` exactly like the preview, so the 3D scene and the camera mirror
  together. The projection is mirror-agnostic (the pose is computed on the un-mirrored image).
- No fixed screen coordinates anywhere: everything derives from the pose and landmarks each frame.

Unit tests (`FaceFitTest`): unprojection round trip, degenerate inputs, measurement, factor clamps, model matrix, visible FOV,
projection, jaw weight, shape adapter.

## 4. Hair algorithm (Classic Short)

1. Attach to the head: the model is placed by `M_face` (rotation, translation, scale), so yaw, pitch and roll are continuous and
   inherited from the tracker, never from the screen.
2. Position from face geometry: offset `o` puts the cap on forehead/temples (canonical landmarks 10 forehead, 234/454 cheeks as width reference).
3. Scale from face width: cheek half-width measured from live landmarks 234/454 against the canonical 7.664 cm gives a width factor;
   clamped to **1 ± 0.10** and smoothed (EMA, 600 ms), updated **only while |yaw| < 22 and |pitch| < 25** so a turned head does not
   skew it. Reset when the face is lost.
4. Occlusion: a depth-only head ellipsoid (`OccluderGlb`: a generated GLB, colour writes off, depth writes on) is drawn with the hair so
   the back of the head hides the back of the hair. The occluder is an **approximation** of a head, not a scan.
5. Smoothing: Phase 2 One Euro filters; on face loss the model hides after the 250 ms grace window and the shape adapter resets.

## 5. Beard algorithm (Short Boxed Beard)

Same chain as hair with these differences:

- Offset `(0, 2.45, -3.9)` cm; the occluder is a jaw/face ellipsoid with a floor (`minYM`) so it does not hide the forehead.
- Width factor from the cheeks as above; **chin factor** from the live chin landmark (152) against the canonical chin, clamped to ±0.10,
  so the beard bottom tracks chin length.
- Mouth movement: the derived GLB carries a `jawOpen` morph. Weight = MediaPipe `jawOpen` blendshape x 1.2 (`jawGain`), clamped, sent
  with each tracking sample. The original GLB cannot do this; the original beard is otherwise a rigid shell.
- **Deformation investigation, honestly:** the asset has no skin or morphs, so real deformation (cheek puff, smile, lip movement) is not
  possible without re-authoring it. Only the jaw-open approximation exists. Per-vertex landmark-driven warping was considered and not
  built: with a 22 k-vertex single shell and no rig it would tear the texture, and it was out of scope for a first prototype.

## 6. Camera and renderer synchronisation

- One native CameraX session (Preview + ImageAnalysis, 4:3 RGBA, long side 640) owned by the Phase 2 `FaceTrackingSession`.
- The tracker hands each `TrackingSample` to the renderer **in the same process** through `ArTrackingBus`; there is no Dart round-trip, and
  Flutter receives only a status event (`detail:"status"`), with full detail only while the debug overlay is on.
- The renderer draws on its own GL thread into a transparent `TextureView` stacked above the camera `PreviewView`. Latest pose wins; no
  queue. No camera pixels are copied to the GPU or to Dart for display.
- The renderer reports tracking-to-render latency (`trackingToRenderMs`) in the debug HUD.

## 7. Photo capture

`CompositeCapture` takes `PreviewView.getBitmap()` and the overlay `TextureView.getBitmap(w, h)`, draws the overlay on the camera frame
(flipping it by hand if mirrored) and writes a JPEG (q94) into the cache; the existing gallery saver then stores it. It is **the actual
composite**, not the raw frame; `CustomArEngine.composeCapture` returns that path unchanged. Resolution equals the on-screen preview size,
not the sensor's full resolution.
Verified on the emulator back camera: 1080 x 2337 JPEG with camera + hair + beard aligned. **Unverified:** whether
`PreviewView.getBitmap()` is already mirrored for the front camera (`PREVIEW_BITMAP_IS_MIRRORED` is an assumption).

## 8. UI and debug mode

- Source chips in the existing filter browser: **2D**, **Snap AR** (if Camera Kit is available) and **3D (prototype)**. 3D is never the default.
- The 3D strip has a "none" tile and the two filters. Hair and beard are independent slots: both can be on together; tapping an active filter
  turns it off; selecting "none" clears both. Switching does not restart the camera.
- They do not use the 2D overlay engine or Camera Kit; Lenses and 2D filters are untouched.
- The chip text "3D (prototype)" is **not localised** (known gap).
- Debug (dev builds only, existing debug button, hidden when `isProduction`): landmarks, axes, yaw/pitch/roll/distance, model bounding boxes,
  per-slot position/rotation/fit/jaw, camera and tracker FPS, inference ms, dropped/invalid frames, render FPS, CPU ms, tracking-to-render ms,
  native heap. "Confidence" is shown as **n/a**: MediaPipe's Face Landmarker gives no per-face confidence. No alignment sliders exist in
  the customer UI.

## 9. Actual test results

**Automated (this machine, 2026-12-22):**

| Suite | Result |
|---|---|
| `flutter test` (whole project) | 879 passed, 17 skipped, **1 failed to load: `test/widget_test.dart`** (already broken before this work: it references a `MyApp` class that does not exist) |
| New Dart tests: `test/custom_ar/prototype` (22), `test/camera/custom_ar_camera_test.dart` (15) | all pass |
| `flutter analyze lib test` | 2 issues, both pre-existing (`app_router.dart:1` unnecessary import; `widget_test.dart:16`) |
| Kotlin unit tests (`:app:testDebugUnitTest`, JDK 17) | **70 run, 0 failures** (44 before Phase 4 + 26 new: FaceFit, FitProfileCodec, OccluderGlb, UprightFrame) |
| `flutter build apk --debug --target-platform android-arm64` | built (369,206,647 B) |
| `flutter build apk --release --split-per-abi` arm64 | built, **128,680,993 B** (Phase 3: 125,968,497; +2.7 MB) |
| Backend | not affected, not run |
| iOS | **not built or tested** (no Xcode) |

**Emulator (Pixel_7a, API 34, software GL; the NASA public-domain portrait shown through the virtual-scene back camera):**

| Scenario | Result |
|---|---|
| Straight face | Tracking aligned (yaw -1, pitch -12, roll -4, ~40 cm for a large crop; ~57 cm for a whole-head poster). Hair cap and beard fit the head and jaw. |
| Hair on / beard on / both | Each loads and renders independently, both together fit (state test + screenshots). |
| Photo capture with effect | 1080 x 2337 JPEG, camera + hair + beard, aligned. |
| Debug HUD | Works; values plausible. |
| Camera flip, front camera with no camera | Handled: the existing "No camera found" screen. |
| Backend switching (never two cameras) | Widget tests pass. |
| Head left/right, tilt, distances, moving face, face loss/reacquire, open mouth, front-camera mirroring, hair<->beard visual switching, clear/reset visual, background/foreground, memory over time | **Not measured live.** The input is a still photograph, so there is no head motion. Logic for each is unit/widget-tested (state, lifecycle, reset-on-loss, clamps); none has been seen on a live face. |

Emulator HUD (software rendering, **not benchmarks**): tracker 0.5 to 2 fps, inference 470 to 1400 ms, render 0 to 2.4 fps.

Other findings: faces smaller than ~30 to 35 % of the frame width are unreliable for MediaPipe's short-range detector (tests used large faces).
Camera Kit crashed inside its own SDK on the emulator when the AVD's front camera was set to `virtualscene`
(`CameraSelector.filter` -> `UnmodifiableCollection.retainAll`); that is Snap's code on the default backend. It is unverified whether the CameraX 1.6.0
pin from Phase 2 contributes. It does not affect the custom backend.

## 10. Model quality limits

- All materials are `BLEND` (alpha-sorted), hair is very dark; with a dark cap texture the hair reads as a **dark band/cap** more than strands.
- Reference head is an ellipsoid; real heads differ. The shape adapter corrects width/chin by at most ±10 %. Heads outside that range will show a gap or
  intrusion (one test hit the 1.10 clamp on width).
- Occluders are ellipsoids, so ears, a high hairline or a big jaw will see small errors.
- The beard is rigid except the jaw-open morph: no cheek, lip or smile deformation, and a closed mouth under a thick beard may look flat.
- No LOD or texture optimisation was done; none appeared necessary on an emulator and device cost is unknown.

## 11. Platform status

**Android:** implemented (above). minSdk 24.
**iOS: not done.** The Phase 3 Metal/Swift renderer was never compiled, and the Phase 4 additions are Android-only (the `FaceFit`
fitting maths, multi-slot renderer, occluder GLB, composite capture exist only in Kotlin). Blockers: no Xcode on this machine (cannot compile, run or sign); a Swift port of `FaceFit`
and the slot/fit/composite bridging is still to do; `MaterialInstance::setColorWrite` use for the occluder in Filament's iOS build is untested. No iOS
code was faked; the custom source is only offered when the native layer reports itself available.

## 12. Preserved behaviour

Camera Kit and its 23 Lenses, the 2D engine, the automatic filter pipeline, Admin Panel, backend/Supabase, Explore navigation, photo/gallery are
unchanged in behaviour (existing suites pass; there is **no on-device Camera Kit run**). Camera Kit remains the default backend and the
custom backend is opt-in through the source chip. Only one provider owns the camera at a time. No BytePlus, Banuba, DeepAR, Lens Studio or external API.

## 13. Remaining blockers and next steps

1. A physical Android device: measure FPS/latency/memory/thermals, tune One Euro and the offsets on real heads, test motion, loss/reacquire, open mouth.
2. Verify front-camera mirroring of overlay and saved photo; confirm `PREVIEW_BITMAP_IS_MIRRORED`.
3. Seeing the jaw morph live with a real mouth.
4. Hair art: current texture is a dark cap; a better asset (or card-hair shading) is an art task.
5. Higher-resolution capture (current: preview-sized).
6. iOS: Xcode machine, Swift port of `FaceFit`, bridge slots/composite, compile and run.
7. Localise the "3D (prototype)" chip; fix the stale `widget_test.dart`.
8. The `face_landmarker.task` licence is still unverified (Phase 2 item).

## 14. Files

Kotlin: `customar/ArTrackingBus.kt`, `UprightFrame.kt`, `FaceTrackingSession.kt` (fix), `render/{FaceFit,OccluderGlb,FitProfileCodec,CompositeCapture,FilamentRenderer,FilamentRendererPlugin,FilamentOverlayView}.kt`.
Dart: `lib/features/custom_ar/prototype/{domain,data,presentation}`, renderer/tracking models and repositories, `camera_controller.dart`, `camera_state.dart`, `camera_screen.dart`, `filter_browser.dart`.
Assets: `assets/models/3d/fit.json`, `assets/models/derived/short_boxed_beard_jaw.glb`. Tools: `lens_studio/tools/{add_jaw_morph,canonical_fit,fit_preview}.py`.


## Addendum (prompt 5): the prototype beard was one of the buggy originals

`lens_studio/blender/generate_filters.py` mis-normalises its "never inside the skin" push for strand beards, collapsing strand roots toward
the face centre (Short Boxed Beard, Full Beard, Goatee, Mustache; not Light Stubble). The Phase 4 prototype beard
(`short_boxed_beard_jaw.glb`) was derived from the affected original. The app now ships the fixed rebuild
(`lens_studio/improved/assets/short_boxed_beard/`, same name and id) with its jaw morph; the originals under `assets/models/3d/` are unchanged.
The Phase 4 emulator result therefore describes the old beard. See `docs/CUSTOM_AR_ENGINE_COMPLETE.md`.
