# AR SDK Evaluation (Step 5)

**Update: Snap Camera Kit has since been chosen as the primary AR engine and integrated on Android (not yet
verified on a physical device; iOS not started). See `SNAP_CAMERA_KIT_INTEGRATION.md`. The text below is the
original evaluation and is kept for reference.**

**Status (original evaluation): vendor SDK decision pending. No vendor AR SDK has been selected, purchased or integrated.**

**Interim engine (built):** `OverlayArEngine` (`mobile/lib/features/camera/ar/overlay_ar_engine.dart`)
draws a filter as a flat 2D picture (PNG/WebP with a transparent background) on the live preview and
into the saved photo, placed from the ML Kit face box, landmarks and eye line. It is free and suits
hair, beards, glasses and caps. It is not a 3D mesh engine: no masks that bend with the face, depth or
animated lenses, so a vendor SDK is still the route for Snapchat-style lenses. Placement constants
(`overlay_placement.dart`) were set from face geometry and unit tests, and need tuning on real faces.
The camera, face-tracking and engine-abstraction foundation is built (free tooling only), so the
SDK can be dropped in behind one interface once approved.

Findings come from vendor/pub.dev pages and third-party comparisons read in December 2026. Several
sources are competitor marketing, so every price and licence term below must be **confirmed with the
vendor before any commitment**. Nothing here was tested on a physical device or with a vendor SDK.

## What the project needs

150 custom AR filters (Snapchat-style lenses): real-time face tracking, face-aligned 2D and ideally 3D
effects (masks, accessories, textures), custom assets authored by the client or us, Flutter on Android
and iOS, commercial use.

"Face detection" (a box and a few points) is not "AR face tracking" (a dense 3D face model that
deforms with expressions and anchors 3D content). Realistic masks need the second.

## Options

| Option | Platforms | Tracking | Custom filters / 3D | Flutter | Cost / licence | Verdict |
|---|---|---|---|---|---|---|
| **Google ML Kit Face Detection** (`google_mlkit_face_detection`) | Android (minSdk 21), iOS 15.5+ | 2D box, 10 landmarks, contours, head yaw/pitch/roll, tracking ids, multi-face. **No 3D mesh** | None. No renderer, no filter format | Plugin exists (community-maintained wrapper of Google's ML Kit) | Free; Google ML Kit terms apply (confirm commercial terms) | **Used for the tracking foundation.** Enough for 2D sticker-style overlays only |
| **Banuba Face AR SDK** (`banuba_sdk`) | iOS 13+, Android 8+ (per vendor) | 3D face mesh, effects | Yes: vendor effect format and tools, custom effects | Official plugin listed by the vendor | **Quote only.** Pricing by monthly active users and platforms/features, or a flat annual fee; licences last one year; 14-day free trial | Strong technical fit; **commercial approval needed** |
| **DeepAR** | iOS, Android | Face tracking with effects | Yes: DeepAR Studio effects | Sources conflict: `deepar_flutter` may be community-maintained and was reported as v0.0.5 (Jan 2023), possibly stale | Free tier is dev/test only (10 MAU, watermark, time limit); published paid tiers: $25/mo (1,000 MAU), $100/mo (5,000), $500/mo (30,000), $1,000/mo (100,000) | Self-serve and cheap to trial; **Flutter plugin health must be verified** |
| **Snap Camera Kit** | iOS 14+, Android, web; iOS Simulator unsupported | Snap's lens tracking | Lenses only via Lens Studio and Snap's approval process; users must accept Snap's terms | No official Flutter SDK (Snap sample uses platform channels; third-party `camerakit_flutter`) | Requires a Snap developer account/app approval; pricing not confirmed in this research | Powerful, but **approval, terms and platform-channel work** make it the riskiest |
| **Native ARCore Augmented Faces + ARKit** | Android (ARCore devices) / iOS (device requirements apply) | 3D face mesh | Fully custom, but each platform needs its own renderer and asset pipeline | Needs custom native plugins | Free | Large native workload and two codebases; not realistic inside the current scope |
| **MediaPipe Face Landmarker** (Apache-2.0) | Android, iOS | 478 3D landmarks | None; you build the renderer | Mostly community plugins; custom native work likely | Free | Viable foundation, but you still build rendering and a filter format |

## Recommendation

1. **Technically**, a vendor AR SDK (Banuba or DeepAR) is the realistic way to deliver 150 Snapchat-style
   lenses. Building 3D face-anchored rendering and an authoring pipeline in-house is a large project
   of its own.
2. **Commercially**, both need a licence. Banuba requires a sales quote; DeepAR pricing is public. Per the
   project terms, third-party SDK costs are billed separately from the quoted development fee.
3. **Suggested next actions, none taken yet:** (a) request a Banuba quote and start its free trial;
   (b) create a DeepAR developer account and test the free tier on a physical device; (c) verify Flutter plugin
   maintenance for whichever you pick; (d) decide the filter authoring tool, since that fixes the asset
   format stored in the `filter-assets` bucket.
4. **If no paid SDK is approved:** the only free route is 2D overlays driven by ML Kit landmarks and head pose
   (sprites that follow eyes/nose/forehead with scale and rotation). That is feasible, but it is not
   3D mask/lens quality and the client should agree to that scope explicitly.

## What was built so the choice stays reversible

`lib/features/camera/` separates: camera hardware (`CameraService`), permissions (surfaced by it as
`CameraFailure`), face tracking (`FaceTracker`, ML Kit implementation), the AR engine boundary (`ArEngine`),
filter asset loading (`FilterAssetLoader`), coordinate mapping and tracking stabilisation (pure, tested).
The shipped `ArEngine` is `UnconfiguredArEngine`: it reports no capabilities, refuses to apply filters, and draws
nothing. To adopt an SDK, implement `ArEngine` and override `arEngineProvider`:

* `applyFilter(filter, assetPath:)` receives the **local** asset file. Downloading from the Step 3 asset
  endpoint, caching (versioned, size-bounded) and 404 handling are already done by `ApiFilterAssetLoader`
  and `FilterAssetCache`; the cache stores any file format.
* `composeCapture(photoPath)` must return a photo with the filter rendered in (upright, matching the preview).
  The capture pipeline refuses to save when a filter is active and the engine cannot do this.
* `onFaces` receives ML Kit results if the SDK wants them; an SDK that tracks internally can ignore them.
* Some SDKs render the camera themselves; in that case also provide a matching `CameraService`.

See `FILTER_INTEGRATION_STATUS.md` for what each of the 150 filters still needs.

## Sources

- Banuba plugin and pricing model: pub.dev `banuba_sdk`; banuba.com blog comparisons (vendor marketing)
- DeepAR tiers and watermark: forum.deepar.ai watermark thread; banuba.com comparisons (competitor)
- Snap Camera Kit: ar.snap.com/camera-kit; developers.snap.com Camera Kit docs and terms; github.com/Snapchat/camera-kit-flutter-sample
- ML Kit plugin requirements: pub.dev `google_mlkit_face_detection`
