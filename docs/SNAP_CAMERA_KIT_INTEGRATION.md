# Snap Camera Kit integration (Android)

**Status: Android integration built and exercised on an Android *emulator*. It has NOT been verified on a
physical device, and no hairstyle or beard Lens has been seen rendering on a face. iOS is not started.**
Read "Verification status" before treating any of this as finished.

## What it does

When Camera Kit is configured and the device supports it, the existing New Looks camera screen runs on
Snap Camera Kit instead of the Flutter `camera` plugin + ML Kit + 2D overlay:

- the live preview is Camera Kit's own render of the camera, embedded in the existing screen;
- the existing filter strip lists the **Snap Lenses** of the configured Lens Group (thumbnail + name) and
  tapping one applies it to the live camera; tapping another switches without restarting the camera;
- front/back flip, shutter, gallery save, lifecycle handling and permissions behave as before;
- the saved photo is Camera Kit's rendered frame with the Lens in it.

If Camera Kit is not available (no token, unsupported device, native failure) the app uses the **existing 2D
overlay engine unchanged**. Only one camera session is ever open: Camera Kit and the Flutter camera plugin
are never open together.

## Architecture

```
CameraScreen (unchanged layout)            FilterBrowser (existing strip, lists Lenses in Camera Kit mode)
      │                                          │
CameraScreenController ── picks a backend per initialize() ──────────────────────────────┐
      │                                                                                  │
      ├─ overlay backend:  CameraPluginService + MlKitFaceTracker + OverlayArEngine      │
      └─ Camera Kit backend: CameraKitCameraService + CameraKitArEngine (CameraOwningArEngine)
                                   │                  │
                            CameraKitBridge (MethodChannel + EventChannel + PlatformView)
                                   │
Android (Kotlin):  CameraKitPlugin ─ CameraKitHost ─ Camera Kit Session + CameraXImageProcessorSource
                   CameraKitPreviewView (PlatformView, hybrid composition)
```

- `CameraKitBridge` (`lib/features/camera/data/camera_kit_bridge.dart`) is the only Dart code that talks to
  native. Channels: `com.newlooks.hairbeard/camerakit` (methods), `.../camerakit/events`, platform view
  `com.newlooks.hairbeard/camerakit_preview`.
- Methods: `availability`, `prepare {front}`, `listLenses`, `applyLens {id, groupId}`, `clearLens`, `capture`,
  `release`. Events: `sessionReady`, `previewStarted`, `lensApplied`, `lensFailed`, `error {code, fatal}`.
- `CameraKitCameraService` implements the existing `CameraService`; `CameraKitArEngine` implements the
  existing `ArEngine` plus the marker `CameraOwningArEngine`. With that engine active the controller does not
  open the camera plugin, does not run ML Kit, and does not compose captures (Camera Kit's output already
  has the Lens, upright and mirrored like the preview).
- **Session lifetime = the preview view.** The native session is created when the Flutter preview view is
  created and fully released (camera, GL, Lens renderer) when it is disposed or `release` is called. Going to
  the background, flipping the camera and leaving the screen all release it; the selected Lens is re-applied
  when the camera comes back.
- **Fallback.** `availability` is checked at every `initialize()`. A fatal native error (for example a rejected
  token) or an "unavailable" failure when starting switches to the 2D engine for the rest of that screen visit,
  closing Camera Kit first. A refused camera permission is reported as a permission problem, not hidden by a
  fallback.
- Lens apply is hardened: Camera Kit drops an apply that is still loading when the next one starts and never
  calls back, so the host answers the older request "no" immediately (the app keeps only the latest tap) and
  gives a stalled load 45 s.

## SDK and dependency versions

| Item | Version | Notes |
|---|---|---|
| Camera Kit Android SDK | **1.51.0** (latest on Maven Central, released 2026-10-29) | `camerakit`, `camerakit-kotlin`, `lenses-bundle`, `support-camerax`: the minimal set from Snap's Android README |
| Maven repository | `mavenCentral()` (already configured) | no extra repository |
| SDK minSdk | 21 | project minSdk is 24 (`flutter.minSdkVersion`): no change |
| SDK Kotlin | 2.2.x (consumer needs a compatible Kotlin) | project Kotlin plugin 2.2.20 |
| Java bytecode | 8 (desugared) | project compiles with Java 17 |
| Project | Flutter (see `flutter --version`), AGP 8.11.1, Gradle 8.14, compileSdk/targetSdk 36 | unchanged |
| CameraX | 1.4.2 (transitive, from `support-camerax`) | the `camera` plugin brings its own CameraX; Gradle picks one version for both |
| OpenGL ES | 3.0 required by Camera Kit | declared `required=false` by the SDK; `Sessions.supported()` is checked at runtime |

No new Dart/pub dependency was added. Snap's `camera-kit-flutter-sample` was read for orientation only: it is a
sample ("not officially supported for production use") that opens Camera Kit's own `CameraActivity` and returns a
file path, so it cannot provide a live Lens switcher inside the existing camera screen. The integration uses
the native Session API directly (as in Snap's `camera-kit-reference` Android samples).

The Snap developer-docs pages for Android integration and release notes returned 404 when fetched; the API
was taken from the published SDK artifacts (sources jars and the `camerakit-api` AAR), the SDK repositories and
the reference samples instead.

## Credentials

Credentials live in `mobile/android/snap.properties`, which is **git-ignored** (`mobile/android/.gitignore`).
`snap.properties.example` (committed, empty values) is the template.

```properties
snap.camerakit.staging.apiToken=        # used by debug / profile builds
snap.camerakit.staging.lensGroupIds=    # comma-separated Lens Group IDs (the Demo Lens Group)
snap.camerakit.production.apiToken=     # used ONLY by release builds
snap.camerakit.production.lensGroupIds=
```

- `app/build.gradle.kts` injects them into the manifest placeholders `cameraKitApiToken` and
  `cameraKitLensGroupIds`; the manifest carries `com.snap.camerakit.api.token` (read by the SDK) and
  `com.newlooks.hairbeard.camerakit.lens_group_ids`.
- **Staging in debug/profile, production only in release.** A release build reads only the production
  values, so the staging token can never ship, and a production token is never used while developing. The
  release APK built during this work contains empty values and the app falls back to the 2D engine.
- The SDK requires the token to be in the app manifest, so a debug APK contains the staging token. Do not
  distribute debug APKs.
- Nothing prints the token: the build script, the plugin (it only checks that it is non-blank) and the logs
  never show it, and native error reports carry the exception class name only.
- Lens Group configured for development: the **Demo Lens Group** from the Snap developer portal (staging).
  It returned 23 Lenses (the "CamKit ..." demo Lenses). None of them is a hairstyle or beard Lens.
- **iOS token:** the value supplied as `IOS_STAGING_API_TOKEN` was byte-for-byte identical to the Android token,
  so it was *not* treated as an iOS credential. A separate iOS staging token is needed before iOS work.

## Setup and how to run (Android)

1. `cp mobile/android/snap.properties.example mobile/android/snap.properties` and fill in the staging values.
2. Use **JDK 17** for Gradle (see "Known problems"):
   `export JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home`
3. `cd mobile && flutter run -d <device>` (debug) or `flutter build apk --release --split-per-abi`.
4. Open the camera, tap the sparkle button, pick a Lens. The first Lens loads from Snap's servers.

While a staging token is used Camera Kit stamps a "Camera Kit Staging" watermark into the images it renders
(seen in the saved photo). A production token (after Snap's approval) removes it.

## Files

Added:
- `mobile/android/app/src/main/kotlin/com/newlooks/hairbeard/camerakit/CameraKitHost.kt`: session, Lenses, capture, lifecycle
- `.../camerakit/CameraKitPlugin.kt`: channels, permission, availability, platform-view registration
- `.../camerakit/CameraKitPreviewView.kt`: the preview platform view and its factory
- `mobile/android/snap.properties.example`
- `mobile/lib/features/camera/data/camera_kit_bridge.dart`
- `mobile/lib/features/camera/data/camera_kit_camera_service.dart`
- `mobile/lib/features/camera/ar/camera_kit_ar_engine.dart`
- `mobile/lib/features/filters/application/snap_lens_providers.dart`
- `mobile/test/camera/camera_kit_test.dart` (unit + widget tests)
- `mobile/integration_test/camera_kit_device_test.dart`, `mobile/test/integration/run_camera_kit_on_device.py`
- `docs/SNAP_CAMERA_KIT_INTEGRATION.md` (this file)

Modified:
- `mobile/android/app/build.gradle.kts` (credentials, dependencies), `mobile/android/.gitignore`
- `mobile/android/app/src/main/AndroidManifest.xml` (two meta-data entries)
- `mobile/android/app/src/main/kotlin/com/newlooks/hairbeard/MainActivity.kt` (registers the plugin)
- `mobile/lib/features/camera/ar/ar_engine.dart` (adds the `CameraOwningArEngine` marker)
- `mobile/lib/features/camera/application/camera_controller.dart`, `camera_state.dart` (backend choice, fallback)
- `mobile/lib/features/camera/presentation/camera_screen.dart`, `mobile/lib/features/filters/presentation/filter_browser.dart`

Several of these files already had uncommitted changes before this work (the package rename to
`com.newlooks.hairbeard`, the bundled filters). Nothing was committed.

BytePlus: no BytePlus / Bytedance / effect-SDK reference exists anywhere in the repository or its git history
(checked in source, Gradle, Podfile and docs), so there was nothing to remove and nothing was reintroduced.

## Verification status

### Automated (terminal)

| Check | Result |
|---|---|
| `flutter analyze` | 2 issues, both pre-existing and in files this work did not touch (`lib/routing/app_router.dart` lint; `test/widget_test.dart` stale `MyApp`) |
| `flutter test` (whole suite) | **628 passed, 17 skipped** (existing end-to-end tests that need `E2E_API_BASE_URL`), **1 failed to load**: `test/widget_test.dart` (stale template, pre-existing). All existing camera/filter tests still pass. |
| New tests `test/camera/camera_kit_test.dart` | 26 tests: backend choice, fallbacks, never two cameras, Lens apply/switch/clear, background/foreground restore, capture, Lens-list cache, channel mapping, filter strip and shutter on the real camera screen (native side faked) |
| Android Gradle debug build (JDK 17) | **Passes** (`:app:assembleDebug`) |
| Android release build, arm64 split (JDK 17) | Passes: **79.4 MB** (39.3 MB before Camera Kit). Release manifest has empty Camera Kit values (staging token not shipped) |
| Secret scan | The token is in no tracked or untracked-unignored file; only in the git-ignored `snap.properties` and Gradle's local cache |

### On-device run: Android EMULATOR only (Pixel_7a, Android 14, software OpenGL ES 3.1)

Run with `python3 test/integration/run_camera_kit_on_device.py emulator-5554` using the real SDK, the real
camera permission dialog, the staging token and the Demo Lens Group over the network. The camera had no face in
view (emulator virtual scene). Last full run: **passed**.

| Step | Result |
|---|---|
| Camera Kit available, chosen as backend | yes (`availability=true`, `backend=cameraKit`) |
| Camera preview starts inside the existing camera screen | yes (full-bleed Camera Kit render; existing buttons and filter strip on top) |
| Demo Lens Group loads | yes: **23 Lenses** returned by Snap, with names and thumbnails shown in the existing strip |
| A Snap Lens renders on the live camera | yes: "Simple Typing Test" visibly runs (its own "LOADING..." overlay over the camera image); "CamKit Cutout" applied |
| Lens switching | yes (Simple Typing Test -> CamKit Cutout, no camera restart) |
| Photo capture with the Lens | yes: a 1080x1920 JPEG saved to `Pictures/New Looks`; it carries Camera Kit's staging watermark, so it came from Camera Kit's render. The Cutout effect itself is not visible because there is no person in the emulator scene |
| Front <-> back flip | yes, Lens kept after each flip |
| Clear Lens | yes |
| Background -> foreground | yes: Camera Kit released, then reopened and the Lens re-applied |
| Disposal | yes: leaving the screen releases the session; no crash or Camera Kit error in the device log |

Lens apply took 10-45 s on this software-GL emulator (see limitations).

### NOT verified

- **Anything on a physical Android device.** The requirement was that nothing is claimed as working until a
  real Lens renders on a physical device. That has not happened: no physical device was connected. The
  emulator results above are evidence the pipeline works, not a device sign-off.
- How any Lens looks on a face, tracking while rotating/moving the head, hair and beard realism: no face was in
  view, and no hairstyle or beard Lens exists yet.
- Real-device Lens load time, frame rate, battery, thermal behaviour.
- Camera Kit's legal consent prompt on a real device.
- The "camera resources properly disposed" requirement was checked only by absence of errors and by the session
  being released in code and tests; no memory/camera-handle profiling was done.
- iOS: not built, not tested.

## Known problems and limitations

- **No physical-device verification yet.** See above. Lens look, tracking quality while rotating the head, and
  real-device speed are all unchecked. The device test (`run_camera_kit_on_device.py`) is ready to run on a phone.
- **No hairstyle / beard Lenses exist yet.** The 10 hairstyles and 5 beards have to be built in Lens Studio
  and published to a Lens Group (see "Next steps"). The existing bundled 2D pictures cannot be used by Camera Kit
  and are hidden from the strip while Camera Kit is active (they remain the fallback).
- **APK size: +40 MB.** Release arm64 APK went from 39.3 MB to 79.4 MB. Almost all of it is one Camera Kit
  native library (~37 MB uncompressed). Use an Android App Bundle / per-ABI APKs (`--split-per-abi`); do not
  ship a universal APK.
- **Staging watermark** in preview and photos until a production token is used.
- **Production token not configured.** Release builds have Camera Kit off (2D engine) until
  `snap.camerakit.production.*` is filled in after Snap's approval.
- **Snap legal consent.** The SDK contains `LegalPromptActivity` (Snap's terms prompt). It did not appear during
  the emulator runs, so how/when it shows on a real device is unverified. Check it, and Snap's attribution and
  terms requirements, before release.
- **Capture is a snapshot** of Camera Kit's processed output (guaranteed to match the preview's orientation and
  mirroring), at Camera Kit's processing resolution (1080x1920 on the emulator), not a separate full-resolution
  still. Camera Kit's `takePhoto` (full-resolution still) exists and can be switched to once orientation is
  checked on a device.
- **Flash is not available** in Camera Kit mode (the flash button is hidden). The face-tracking debug toggle is
  also hidden (it belongs to the ML Kit pipeline).
- **Lens load time.** On the software-GL emulator a Lens took 10-45 s to apply; a phone should be far faster
  but this is unmeasured. The tile shows a spinner while loading and a failure shows the existing "could not
  apply" message.
- A permanently denied camera permission is reported as "denied" (same as the existing camera behaviour).
- iOS: not implemented. `MethodChannelCameraKitBridge` is Android-only; iOS always uses the 2D engine.

### Known problems in the environment (not caused by this work)

- **JDK 25 breaks Kotlin compilation.** This machine's default JDK and Android Studio's bundled JDK are both
  `25.0.3`; the Kotlin 2.2.20 compiler fails to parse that version string (`IllegalArgumentException: 25.0.3`).
  Builds only worked while Kotlin outputs were up to date. Use JDK 17 (`JAVA_HOME=...temurin-17.jdk/Contents/Home`)
  for any Gradle / `flutter build` / `flutter run`, or upgrade the Kotlin Gradle plugin.
- `test/widget_test.dart` is the stale default Flutter template (`MyApp` no longer exists) and fails to compile;
  `lib/routing/app_router.dart` has an unnecessary-import lint. Both pre-date this work.

## Next steps

1. Run `python3 test/integration/run_camera_kit_on_device.py <device-id> --screenshots <dir>` on a physical
   Android phone with a face in view, and look at the screenshots and the saved photo.
2. Build the 10 hairstyle and 5 beard Lenses in Lens Studio (hair segmentation / face tracking), publish them
   to a Lens Group in My Lenses, and add that Group ID to `snap.camerakit.*.lensGroupIds`.
3. Get Snap's production approval and token; fill the `production` values; remove the watermark.
4. iOS: obtain a separate iOS staging token, add the Camera Kit iOS SDK (Swift Package Manager), and implement
   the same channel contract with a Swift platform view; keep iOS on the 2D engine until then.

## Hairstyle / beard Lens categories (added 2026-12-20)

The filter strip in Camera Kit mode now sorts Lenses into **Hairstyles**, **Beards** and **Snap Lenses** chips, by Lens name
(`snapLensCategoryName` in `snap_lens_providers.dart`; Snap's API has no category field). The chips appear only when the Lens
list holds more than one kind, so the 23 Demo Lenses alone show exactly what they showed before. The Lens Group id still
travels with each Lens, so the new filters can live in their **own custom Lens Group**: add its id after the Demo group in
`snap.camerakit.staging.lensGroupIds` (comma separated). Nothing else in the integration changed (Kotlin bridge, camera UI,
single camera session, token handling).

The 3D models for the ten new Lenses are in `lens_studio/` (see its README). No `.lens` package exists yet: Lens Studio authoring
and the Snap Portal Lens Group are manual steps, so these Lenses have **not** been loaded or seen in Camera Kit.
