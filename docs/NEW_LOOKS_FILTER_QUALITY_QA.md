# New Looks – AR Filter Quality Audit, Testing & Fixing

Status: **INTERIM.** Emulator still-photo testing is done; live-camera testing on a physical phone, yawed-face testing and several filter groups are still open (section 7).
Nothing is committed, pushed or deployed. Nothing was sent to Railway. No production data was changed. No paid tools were used.

## 1. Test environment (what was and was not used)

| Item | Detail |
|---|---|
| Emulator | New disposable AVD `QA_Disposable`: Pixel 7a profile, Android 14 (API 34), arm64, `-gpu host` (Apple M1 GL translation). Created fresh; the older `Pixel_7a` AVD was not wiped. |
| Data partition | **5 GB, not the requested 12 GB.** A 12 GB partition needs about 14.7 GB free at creation; the Mac had about 7 GB free. |
| Physical Android device | **NOT AVAILABLE.** Physical-device verification has NOT been done for any filter. |
| Camera / face source | **No real camera and no real face.** The emulator has no webcam attached (`hw.camera.front=none`; back camera is the emulator's synthetic scene, which has no face). An early session used the webcam with approval; the owner then asked to stop, and none of the results below use it. |
| Test images | The only images available in the repo: 10 stock illustrations of faces (192 px, near-frontal, they already show hair). **The requested yawed/left/right photos in `qa_photos/` were not present**, so no angle testing was possible. All alignment statements below are frontal, on illustrated (not photographic) faces. |
| Software GL (`swiftshader_indirect`) | The 3D renderer shows nothing (GL error `0x506`). Confirmed with the original renderer, so it is not a regression. Use `-gpu host` or a real device. |
| Numbers | Any FPS/latency from an earlier session were Mac-GPU emulator values and are **not phone benchmarks**. |

## 2. Per-filter status

Status categories: Implemented · Automated tests passed · Emulator verified · Physical-device verified · Needs improvement · Blocked.
"VERIFIED" is not claimed for any filter (it needs a real human face on a physical device).

"Emulator (photo)" = drawn on a still image in the gallery try-on screen on `QA_Disposable`, frontal pose, illustrated face. It shows that the right model loads, draws, avoids the eyes/nose, and clears; it does **not** show alignment on a real face or head tracking.

### 3D hairstyles (10)
| Filter | Implemented | Automated tests | Emulator (photo) | Physical device |
|---|---|---|---|---|
| Classic Short | Yes | Yes | Draws, face unobstructed, removal clears | No |
| Textured Crop | Yes | Yes | Draws, removal clears | No |
| Side Part | Yes | Yes | Draws; in a combination with a beard works | No |
| Modern Quiff | Yes | Yes | Draws | No |
| Curly Top | Yes | Yes | Draws | No |
| Pompadour, Slick Back, Undercut, Wavy Medium, Long Layered | Yes | Yes | **Not tested on photo in this pass.** (Seen earlier only in the withdrawn webcam session: frontal fit looked reasonable after the occluder fix.) | No |

### 3D beards and moustache (5)
| Filter | Implemented | Automated tests | Emulator (photo) | Physical device |
|---|---|---|---|---|
| Light Stubble | Yes | Yes | Draws on jaw/cheeks, mouth area left clear | No |
| Short Boxed Beard | Yes | Yes | Draws on jaw | No |
| Full Beard | Yes | Yes | Draws on jaw | No |
| Goatee | Yes | Yes | Draws, but sits low on the illustrated chin (this cartoon chin is longer than a real one: not a conclusion) | No |
| Mustache | Yes | Yes | Draws under the nose | No |

Jaw movement with an open mouth cannot be tested on a still photo: **not tested.**

### Other groups
| Group | Status |
|---|---|
| Complete Look (hair + beard + moustache, no duplicate moustache) | Automated tests passed. Emulator (photo): hair + beard works; choosing a beard that already includes a moustache replaces the separate moustache (no duplicate); Reset all clears everything. Live-camera Complete Look: not tested. |
| Photo capture with the effect (live camera) | Not tested (no face source). |
| Save preview on a photo | Emulator (photo): saved file is created in `Pictures/New Looks`, original resolution, contains the hair and beard. |
| 2D filters | Existing, unmodified. **Not tested in this pass.** |
| Snapchat Demo Lenses (Camera Kit) | **Blocked**: needs sign-in/network; the QA build has no sign-in. |
| Switching, lifecycle (background/foreground), large head angles, distance, long sessions | **Not tested.** |

## 3. Problems found, root causes and code changes

### 3.1 Black wedge / flat panel across eyes and nose (hairstyles)
- **Root cause:** the hair depth occluder was only a skull ellipsoid cut at eye level, so back-of-head hair was drawn through the lower face.
- **Fix:** `FitProfileCodec.kt` adds a lower-face occluder to hair profiles that lack one (not for beards, not when `lowerFaceOccluder:false`, not twice). `backend/app/services/model_3d.py` emits the same occluder for new Admin uploads (backend change is local only, **not pushed or deployed**). No global model scaling was changed; `fit.json`, `catalog.json` and the database were not touched.
- **Tests:** four cases in `FitProfileCodecTest.kt`; backend suite passes.
- **Re-test (this pass, emulator photo):** Classic Short, Textured Crop, Side Part, Modern Quiff and Curly Top draw with the eyes, nose and cheeks clear; no black wedge or grey panel. Not re-tested on tilted/turned heads (no such images).

### 3.2 Stale hair left on screen after switching a style off
- **Cause (earlier):** the idle-render skip drew only one clearing frame; the renderer now draws 8 empty frames after content disappears (`SETTLE_FRAMES`, `FilamentRenderer.kt`).
- **Re-test (this pass):** on the still-photo screen, switching a style off by tapping it again, and "Reset all", both cleared the overlay immediately (3 before/after captures). The photo screen uses the same renderer loop. **Not verified on the live camera path** (no face source); treat it as verified for the shared renderer, unverified for live tracking.

### 3.3 NEW: still-photo try-on rejected every photo (real bug in the earlier gallery feature)
- **Symptom:** every photo showed "This photo could not be prepared".
- **Root cause:** `trackStill` and the composite-save path validated the photo with `ModelSources.isFileAllowed`, which only accepts `.glb` models, so the native side always answered `bad_arguments`. The Dart tests use a fake renderer, so they could not see it.
- **Fix:** new `ModelSources.isImageAllowed` (JPEG/PNG/WebP inside the app's files/cache dir, same traversal/symlink protection) used in `trackStill` and `captureComposite`.
- **Tests:** `ModelSourcesTest.photosMustBeImagesInsideAnAllowedDirectory` (also asserts a photo is not accepted as a model and vice versa). Verified on the emulator: the photo loads and a face is found.

### 3.4 NEW: a chosen style never appeared on the photo (real bug in the earlier gallery feature)
- **Symptom:** tapping a style in the photo try-on sheet did nothing; the sheet kept saying "Nothing selected".
- **Root cause:** `photoTryOnEngineProvider` is an `autoDispose` provider, but the screen only used `ref.read`. With no listener, each read could build a brand-new engine and dispose the previous one, losing the chosen look. The widget tests used a fixed-value override, which hid it.
- **Fix:** `photo_try_on_screen.dart` now holds one engine for the screen's lifetime (`ref.listenManual` keep-alive).
- **Test:** `the screen keeps ONE engine …` in `photo_try_on_test.dart` uses a factory override. Verified to FAIL without the fix (5 engines built) and pass with it (1). Verified on the emulator: styles now draw.

### 3.5 Open: width fit factor looks permanently saturated (not changed, as instructed)
- The HUD showed `fit 1.10/0.90/1.10`. An offline probe (MediaPipe 1.5.0, same model file and same unprojection maths as `FaceFit.landmarkInCanonical`) on the 10 stock faces gave a raw cheek half-width ratio of 1.28–1.32 on every face; scaling the landmark depth term 0 / 0.5 / 1 / -1 gave about 1.05 / 1.18 / 1.30 / 0.81. The depth (z) term drives the excess, which points at its scale or sign rather than real face differences. Consequence: all hair/beards get a constant +10% width instead of adapting.
- **The depth calculation was deliberately left unchanged** until yawed face photos can be measured. The probe's numbers come from frontal 192 px illustrations and are indicative only.

### 3.6 Observations
- On the illustrated face, Classic Short's fringe edge looks ragged; Side Part shows a faint curved seam line across the top. These may be model/MSAA artefacts on the emulator; not investigated on a real GPU.
- Goatee sits low on the illustrated chin (see section 2).

## 4. Performance
**No new performance measurements were taken in this pass** (still-photo screen, debug build). Earlier Mac-GPU emulator figures (camera ~29 fps, render ~40 fps, ~150 MB native heap) are not phone benchmarks. No profiler, CPU/GPU, long-session or phone measurements exist, so no performance claim can be made for real devices.

## 5. Automated checks run
| Check | Result |
|---|---|
| Backend `pytest` / `ruff` | 487 passed / clean (local only; nothing pushed) |
| Kotlin unit tests (`:app:testDebugUnitTest`, JDK 17) | pass (includes the new `ModelSourcesTest` case) |
| `flutter analyze` | 2 known baseline issues only (`app_router.dart` unnecessary import, `widget_test.dart` `MyApp`) |
| `flutter test` | 1041 passed, 17 skipped, 1 failed (the known `widget_test.dart` baseline) |
| Admin `npm test` / `npm run build` | 180 passed / build OK (earlier in this pass; Admin code unchanged since) |
| Swift host tests | 93 checks, 0 failures (earlier in this pass; unchanged since) |
| Android debug build (arm64) and QA debug/profile builds | OK |
| Android release build | passed in the earlier task; not re-run in this pass |

## 6. QA-only tooling (not part of the shipped app)
- `mobile/tool/qa/qa_camera_main.dart`: real camera screen without sign-in.
- `mobile/tool/qa/qa_photo_main.dart`: lists images pushed to the app's external files folder and opens the real photo try-on screen (images are copied into the app cache first, as the renderer requires).
Both only use the real app code and never sign in.
The photo try-on source also had two QA-only debug lines added and removed again; none remain.

## 7. Remaining issues / work
1. **Physical-device verification of every filter (mandatory, not done).**
2. **Yawed face photos (front/left/right) were not provided** (`qa_photos/` did not exist), so no angle test and no decision on the depth-term bias (3.5).
3. Live-camera checks with a face: stale-hair-after-None on the camera path, tracking while moving, jaw morph, distance, lifecycle, capture with the effect, switching.
4. Photo-screen coverage of the remaining 5 hairstyles, and 2D filters.
5. Snapchat Demo Lenses: needs a signed-in build/network.
6. Admin Panel upload → process → preview → publish in a browser (must not write to production data; needs a non-production backend or explicit approval). **Backend push to Railway was not done** and needs explicit approval.
7. The emulator partition is 5 GB (12 GB needs about 8 GB more free disk on the Mac). The Mac disk was near-full several times during testing.
8. Profiler / long-session / memory measurements on a phone.

## 8. Final client acceptance steps (physical Android phone, Android 9+)
1. Install a build with the correct backend configuration; sign in; open the camera; grant permission.
2. For each of the 10 hairstyles, 4 beards and the moustache: confirm it sits naturally on the head/jaw. Turn left/right (~30°), nod, tilt, move closer/further: it must follow without lag, drift or floating. Open the mouth with a beard: the jaw must follow.
3. Switch quickly between looks, choose "None", confirm nothing remains on screen.
4. Preview Complete Look: hair + beard, hair + moustache, hair + beard + moustache; only one moustache at a time; Reset clears all.
5. Take a photo with each style; the saved photo must contain the effect.
6. Gallery → try-on on a clear frontal photo: the photo loads, styles appear, Save preview saves a picture with the style; it is labelled a still preview.
7. Send the app to the background and back; camera and look recover.
8. Record FPS from the debug build's HUD (`FACE_TRACKING_DEBUG=true`) and note the device model.
