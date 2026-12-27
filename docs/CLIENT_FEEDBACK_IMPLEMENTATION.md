# Client feedback implementation (six changes)

Status of the work done for the "New Looks – Client Feedback Implementation & UX Improvements" request. Nothing here is committed or deployed.
**No physical device was available**, so nothing in this document claims a measured FPS, jitter, thermal or alignment result: every number
that is not a unit-test count is marked as unverified.

## 1. "Face+" removed from the camera

There is no control literally named "Face+" in the code. The control removed from the customer camera is the face-sparkle button
(`Icons.face_retouching_natural`, tooltip "Show tracking debug") in the right toolbar: a developer toggle for the tracking overlay that was
shown whenever the build was not production. It is now only built with `--dart-define=FACE_TRACKING_DEBUG=true`
(`face_tracking_debug_flag.dart`). Camera switching, flash, face tracking and the filter strip are untouched. **If the client meant another
control, this needs a one-line change.**

## 2. Gallery

`GalleryScreen` keeps "Choose from gallery" and "Open photos app" and now explains that photos can be tried on. After a photo is chosen
a "Try hairstyles & beards" button opens `PhotoTryOnScreen`:

* Android: `trackStill` (native) turns the photo upright (EXIF), shrinks it to ≤1600 px, and finds the face with the same MediaPipe model as
  the camera in IMAGE mode; the result goes through the same `TrackingPipeline` as a camera frame and is handed to the same Filament
  renderer (`publishStill` after `ready`). The photo is shown in a box with its own aspect ratio and the transparent 3D surface fills that box
  exactly (no cover-fit crop to get wrong).
* It is labelled "Still photo" and says it does not follow movement; it never claims live 3D AR. "Save preview" composes the photo with the
  overlay (`captureComposite(background:)`) and saves a NEW picture; the original is never modified. Photos taken with New Looks stay in the
  "New Looks" album.
* The live 3D renderer has one GL surface, so the camera's gallery button releases the camera and surface before opening the gallery and
  restores them on return (never two camera sessions or two surfaces).
* iOS has no Filament renderer yet: the screen says so and the gallery still picks and shows photos.
* A photo with no clear face, an unreadable photo, and an unavailable renderer each have their own message.

## 3. Internet required

`lib/core/connectivity/`: start-up and ongoing verification is `GET <api>/health` expecting HTTP 200 `{"status":"ok"}` (a captive portal or a
Wi-Fi without internet does not count), with `connectivity_plus` only used to notice network changes. A failure while online is confirmed by a
second probe before the app is blocked. `ConnectivityGate` draws a No-Internet screen (Retry, automatic retry every 3 s, "connection lost"
wording mid-session) as an OVERLAY over the app, so the camera, router and session are never rebuilt or re-initialised and are restored as
they were. Models saved on the device are never opened while offline (`CustomArModelException('offline')`). There is no offline mode.

## 4. "Download 3D Filters"

The Flutter app had no manual download button; the only related control was the Settings tile "Downloaded 3D filters". Models are now saved in
the background after sign-in, only on an unmetered connection, one at a time, under a 120 MB budget (`CustomArPrefetcher`); the existing
400 MB LRU limit and SHA-256 verification are unchanged. The Settings tile ("3D filter storage") shows count and size, explains that saved
filters make looks open faster but do not work offline, and keeps "clear".

## 5. Filter performance and alignment (native, Android)

Found by reading the whole path (not by measurement), and changed:

| Cause | Change |
|---|---|
| The pose of an analysed frame is old when drawn; the audit asked for prediction and none existed | `PosePredictor`: constant-velocity extrapolation of the smoothed pose by (sample age − preview latency), dead band, caps (3 cm / 10° / 70 ms), no prediction while the face is only "held" |
| A new model was drawn before its depth occluders existed (occluders were queued last) | The model is hidden until its occluders are in (1.5 s safety limit), the old model stays until then, occluders are queued first |
| Each layer measured the face separately | One shared `ShapeAdapter`, so hair, beard and moustache always agree |
| Hair height was never fitted | Hairline follows the measured forehead (landmark 10), clamped like the other adaptations; `adaptHairline` can switch it off per profile |
| 4× MSAA on alpha-blended hair is expensive; no adaptive quality | `QualityGovernor` steps 4× → 2× → off after two consecutive slow windows; never steps up |
| Rendering with nothing on screen | Frames are skipped when nothing is shown (after one clearing frame) |

Not changed: the 3D models (nothing regenerated), the 2D fallback, and the One-Euro smoothing constants (no device data to tune them).
Known limits: beards are rigid apart from the `jawOpen` morph (no smile/cheek deformation); the prediction gain and the 45 ms preview latency are
starting values.

## 6. Preview Complete Look

* `LookSlot {hair, beard, moustache}`: three independent layers on one tracked face (the moustache has its own native slot and uses beard fit
  maths). `LookSelection.choose` enforces the rules in one place: choosing the one already on removes it; a beard that includes a moustache
  removes/refuses a separate moustache and says so (no duplicate geometry).
* "Preview Complete Look" button on the 3D camera (above the filter strip) opens a sheet with one row per layer, per-layer removal, and
  "Reset all". A Moustaches chip was added to the filter browser. The same sheet is used in the gallery photo preview.
* **Data caveat:** which beards include a moustache is decided from `fit.includesMoustache` / `fit.slot` when present, else from the model name
  (e.g. "goatee" does not, "full beard" does). The admin catalogue and public API do not carry this yet, so it is a heuristic until it is filled in.

## Verification (automated only)

| Check | Result |
|---|---|
| `flutter analyze` | 2 issues, both present before this work (`app_router.dart` import, `widget_test.dart` `MyApp`) |
| `flutter test` | 1040 passed, 17 skipped, 1 failed (`widget_test.dart`, failing before this work); baseline was 972 passed |
| Android unit tests (`:app:testDebugUnitTest`, JDK 17) | pass, including predictor, governor, hairline, codec and still-photo maths |
| `flutter build apk --debug` | built, 416 MB |
| `flutter build apk --release --split-per-abi` | built (Google's TEST AdMob id passed for this local build only): arm64 135.4 MB, armv7 107.3 MB, x86_64 143.4 MB. Earlier docs recorded ≈128.7–130.8 MB arm64; the +5–7 MB was not attributed (no baseline build was made) |
| Backend `pytest` / `ruff` | 487 passed / clean (backend not modified) |
| Admin `npm test` / lint / build | 180 passed / clean / built (admin not modified) |
| iOS Swift host tests | 93 checks, 0 failures (iOS not modified) |

The synthetic lag benchmark in `PosePredictorTest` (constant 100°/s turn, 55 ms pipeline delay: 2.0° → 0.0° error) is a model of the maths, not a
device measurement.

## NOT verified

* Alignment, jitter, FPS, memory, thermals and smoothness on any real face or physical device (Android or iOS). The Android changes to
  `FilamentRenderer.kt` compile and their pure parts are unit-tested, but the renderer was never run.
* The still-photo path (`StillPhoto.kt`, `trackStill`, composite) was never executed on a device or emulator; only its arithmetic is tested.
* The camera → gallery → camera hand-over of the single GL surface and the connectivity overlay on a real network.
* iOS: no renderer exists; nothing 3D was built for iOS.
