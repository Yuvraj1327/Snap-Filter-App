# New Looks custom offline 3D AR engine: complete status (prompt 5)

**Read this first.** Everything below states what was verified and how. Nothing was tested on a physical phone, nothing was run on iOS,
nothing touched Supabase staging or production, and Snapchat Camera Kit is **still in the app** (removal is pending, section 12).

## 0. Scope decision taken during this work

Prompt 5 asked for 150 filters. Partway through, the owner changed the scope: *"do NOT generate all 100-150 filters; create only 10-15
test filters (5-7 hairstyles, 5-8 beards), verify them on real devices, then we generate the rest."*

* **The test set is the 10 models bundled with the app: 5 hairstyles and 5 beards** (section 4). This is the set to evaluate on devices.
* The 140 extra models had **already been generated locally** (reproducible Blender scripts, `lens_studio/assets/<id>/`, untracked) before
  that message arrived. They are **not** wired into the app, **not** uploaded, **not** published, and none is bundled. They are
  unreviewed on devices and some are known to be weak (section 4.3). They are kept only so the owner can decide what to do with them;
  they can be deleted without affecting anything else. No further generation was done after the message.
* `backend/scripts/import_custom_catalogue.py` defaults to the 10-model test set; all 150 need `--whole-catalogue`.

## 1. Architecture (final)

```
Flutter UI (Explore / camera / settings)            Admin (React)               FastAPI backend            Supabase
  CustomArLibrary = bundled(fit.json) + catalogue     Upload 3D model (.glb)      /admin/filters/auto-3d     Postgres: filters.model_*
  CustomArModelStore: download once, verify, cache    analysis + fit (read-only)  GLB analyzer + fit         Storage: filter-assets/previews
  CustomArEngine -> ArRendererRepository              publish / unpublish         /filters?provider=custom_3d (migration written,
        |  (method channels)                                                      /filters/{id}/asset (signed)  NOT applied anywhere)
Native (Android): CameraX -> MediaPipe Face Landmarker -> ArTrackingBus -> Filament renderer on a TextureView
                  CompositeCapture (preview + 3D) for photos
```

* Everything that touches faces runs on the device: camera frames, landmark detection, pose, rendering, photo composite. The backend only
  stores metadata and files and hands out signed URLs. No external AR API, no cloud face processing, no paid SDK.
* The custom engine is a `CameraOwningArEngine` beside the 2D overlay engine and Snap Camera Kit; only one camera session is open at a time.
* Details per layer: `docs/CUSTOM_AR_ENGINE_AUDIT.md`, `docs/MEDIAPIPE_FACE_TRACKING.md`, `docs/FILAMENT_3D_RENDERER.md`, `docs/CUSTOM_AR_PROTOTYPE.md`.

## 2. MediaPipe configuration

MediaPipe tasks-vision 1.5.0 Face Landmarker, bundled model (3.76 MB, never downloaded), one face, 478 landmarks, 52 blendshapes, one 4x4
facial transformation matrix, CPU delegate by default (GPU opt-in, falls back to CPU). CameraX 1.6.0 feeds frames; rotation is applied by
the app (`UprightFrame`). The result has no per-face confidence, so `confidence` is `null`. Smoothing/loss handling is in Dart
(`face_tracking`): landmarks are filtered, the filter is hidden when the face is lost and re-shown when it returns. Full table in
`docs/MEDIAPIPE_FACE_TRACKING.md`.

## 3. Filament configuration

Filament 1.75.1 (gltfio ubershader), OpenGL, non-opaque `TextureView` over the camera preview, linear tone mapping, FXAA + 4x MSAA,
translucent blend, transparent clear. Hair/beard cards are alpha-blended. A depth-only ellipsoid occluder (hides the part of a hairstyle
behind the head / the beard behind the jaw) is built in code (no custom material, `matc` was never run). Two independent slots (hair,
beard) so both can be on at once. Details: `docs/FILAMENT_3D_RENDERER.md`.

## 4. The filters

### 4.1 The test set (bundled, what to evaluate on a device)

| # | Kind | Name | Model | Size |
|---|---|---|---|---|
| 1 | hair | Classic Short | `assets/models/3d/classic_short.glb` | 1.13 MB |
| 2 | hair | Textured Crop | `assets/models/3d/textured_crop.glb` | 1.14 MB |
| 3 | hair | Side Part | `assets/models/3d/side_part.glb` | 1.19 MB |
| 4 | hair | Modern Quiff | `assets/models/3d/modern_quiff.glb` | 1.24 MB |
| 5 | hair | Curly Top | `assets/models/3d/curly_top.glb` | 1.20 MB |
| 6 | beard | Light Stubble | `assets/models/derived/light_stubble_jaw.glb` | 1.50 MB |
| 7 | beard | Short Boxed Beard | `assets/models/derived/short_boxed_beard_jaw.glb` | 1.21 MB |
| 8 | beard | Full Beard | `assets/models/derived/full_beard_jaw.glb` | 1.44 MB |
| 9 | beard | Goatee | `assets/models/derived/goatee_jaw.glb` | 0.76 MB |
| 10 | beard | Mustache | `assets/models/derived/mustache_jaw.glb` | 0.55 MB |

Total 11.4 MB. The 5 hairstyle files are the original, untouched GLBs (the Phase 3 test proves they are byte-identical to
`lens_studio/assets`). The beard files are the originals plus a `jawOpen` morph target (`lens_studio/tools/add_jaw_morph.py`), so the beard
follows the mouth. Each has its own geometry and textures. Name, thumbnail, SHA-256 and fit are in `mobile/assets/models/3d/fit.json`,
generated by `lens_studio/tools/export_bundled.py` from `lens_studio/catalog/catalog.json`.

**Defect found in the original generator** (`lens_studio/blender/generate_filters.py`): the "never inside the skin" push for strand
beards is mis-normalised, collapsing strand roots toward the face centre. It affects the original Short Boxed Beard, Full Beard, Goatee and
Mustache (so **the Phase 4 prototype beard was one of the affected models**). Light Stubble is a shell and is unaffected. The originals
were not modified. Fixed rebuilds are in `lens_studio/improved/assets/`, and those are what the app now ships for the four beards
(rebuilt with `generate_catalog.py --improved`). On-device appearance of these rebuilt beards has not been seen.

### 4.2 Quality, honestly

Stylised hair-card ribbons on a clay mannequin, not photoreal. Many short cuts look alike from the front. The Blender previews are mannequin renders
(`previewKind: mannequin_render`), not photos of a real face; **they are no longer shown in the app**: see section 15 (human previews).

### 4.3 The other 140 (generated, not integrated)

100 hairstyles and 50 beards in total exist in the manifest (`lens_studio/catalog/catalog.json`: 150 entries, 150 analyzer-`ok`,
148.6 MB). All 20 names requested in the brief are present (Pompadour, Undercut, Van Dyke, Balbo, Anchor Beard, Extended Goatee...). Known weak
ones, flagged `knownIssue`: five "ropes" (short_dreads, long_dreads, box_braids, twists_medium, freeform_locs) and two "rows"
(cornrows, braided_cornrows) are drawn as long strand cards and look like loose hair, not braids/locs. Reviewed on the preview renders only.
Not reviewed: the other ~130. A real-face judgment is required before any of them is published.

## 5. Automatic alignment (no manual X/Y/rotation)

All models are authored on one reference head (metres, glTF Y-up, face +Z, origin mid-skull: skull ellipsoid radii .078/.115/.095, lower
face centre (0,-0.04,0.012) radii .071/.078/.088). The fit is never hand-entered:

* A fixed per-kind template maps the reference head onto MediaPipe's canonical face (hair offset (0,2.7,-4.2) cm, beard (0,2.45,-3.9) cm).
* For every model the backend analyzer (`backend/app/services/model_3d.py`, also used to produce the bundled `fit.json`) **measures** it
  against the template: kind from the geometry, penetration into the head, contact with the head, head-contact width -> `modelScale`
  (only when the model is wider than the template or within 5%; a narrow contact is a style, not a smaller model, so goatees and mustaches
  keep scale 1; this was a bug I found and fixed in this session: they had been inflated 1.25x), occluder ellipsoids, jaw morph presence.
* A model that does not sit on the template is flagged `needs_review` and cannot be published; it is never silently rescaled.
* At runtime: the pose matrix drives position/rotation; width (and chin for beards) adapt to the tracked face within +-10%; the jawOpen
  blendshape drives the beard morph; the model is hidden when the face is lost; the mirror state follows the camera; one native clock
  keeps tracking and rendering in sync. The maths is in `FaceFit.kt` and documented in `CUSTOM_AR_PROTOTYPE.md`.
* The bundled originals now use the analyzer's measured fit (e.g. Classic Short `modelScale` 0.964, previously a hand 1.0). That is a small
  change from what was looked at in Phase 4 and **has not been re-verified on a device**.

## 6. Explore tab, camera, switching

* Chips: **All / Hairstyles / Beards / 3D AR / Legacy 2D Filters** (+ Snap Lenses only where Camera Kit runs). Each card shows the name,
  thumbnail, category, a type badge ("3D AR" for a 3D model, "2D Filter" for a picture) and the type in words ("3D model" / "2D overlay"),
  and a Try On button. A picture is never labelled 3D.
* Try On a 3D card opens the custom engine and loads that model through the existing 3D camera path; a second Try On while the camera is
  open switches models in the same camera session (unit-tested: the native tracking start count stays 1). 3D cards only exist when the
  device can run the custom engine. Unpublished or unusable filters are not shown (the API lists active ones only; a catalogue entry
  without valid model data is dropped client-side).
* In the camera, the "3D AR" source has All / Hairstyles / Beards chips and a thumbnail strip; one hairstyle and one beard can be on together.
* Photo capture uses the native composite of preview + 3D (unit-tested for the 3D camera; unchanged native code).

## 7. Admin panel

`Filters` page: **Upload 3D model** (primary) and **Upload 2D picture** are separate actions. 3D flow: choose a `.glb`, choose
Hairstyles or Beards, optional name, optional thumbnail (otherwise one is drawn automatically) -> backend validates, measures, fits ->
review screen with the automatic schematic preview, thumbnail, status badge, geometry/material table (size, triangles, textures, extents,
shape detected, penetration/contact), the read-only fit, problems/warnings -> **Publish** (enabled only when the analysis is `ok`),
**Keep as draft**, **Discard**. The list has a Type column (3D model / 2D image / Snap...). A 3D filter's file manager hides the AR-asset swap
slot (replace by uploading a new GLB). There are no offset/rotation/scale fields. Safe optimisation: none is done server-side; the stored
GLB is the upload byte-for-byte (limits: 8 MB, 140k triangles, textures <= 2048 px, PNG/JPEG only). **Limit:** the preview is a flat-shaded
schematic (front/side, Pillow), not an interactive 3D viewer.

## 8. Offline model management

`CustomArModelStore`: download on demand (`GET /filters/{id}/asset` -> signed URL), verify size and SHA-256 against the backend's
measurement, store atomically (`.part` then rename) at `<app support>/custom_ar_models/<filterId>/<sha>.glb`, reuse with zero network
afterwards (offline works, also after a restart), re-download if a cached file no longer verifies, one shared download per model,
a new version replaces the old, LRU eviction past 400 MB, `clear()` deletes only that folder. Failures map to: offline, withdrawn (404),
download failed, corrupt, each with a user notice. Essential models are bundled (section 4.1). A remembered catalogue list lets Explore
show downloaded models offline (their previews are kept on the device too, section 15). Settings has a "Downloaded 3D
filters" tile (count + size, delete). Everything is unit-tested with a real temp directory and fake downloads; **never exercised against a
real network or real storage.**

## 9. Android and iOS

* **Android:** implemented (Kotlin: tracking, renderer, composite), Kotlin unit tests pass, builds produced (section 11). **Not run on a
  physical device.** Last on-device-like evidence is the Phase 4 emulator run (software GL, not representative of performance).
* **iOS:** a Swift tracking plugin exists from Phase 2 (written against the documented API from the pod, not compiled). There is **no iOS
  renderer** (no Filament iOS integration) and this machine has no Xcode, so the iOS custom engine is **not implemented end to end and
  not verified**. `flutter build` of iOS was not run. iOS support must not be claimed.

## 10. Tests run (all in the terminal, no browser)

| Suite | Result |
|---|---|
| Backend `pytest` (real local PostgreSQL 16, all migrations applied) | **440 passed** |
| Backend `ruff check` | clean |
| Flutter `flutter test` | **921 passed, 17 skipped, 1 failed**: the failure is `test/widget_test.dart` (references a class `MyApp` that does not exist; failed before this work) |
| Flutter `flutter analyze` | 2 issues, both pre-existing (`app_router.dart` unnecessary import, `widget_test.dart`) |
| Kotlin `testDebugUnitTest` | **71 tests, 0 failures** (incl. a new test that runs the native GLB validator over all 150 models) |
| Admin `npm test` (SSR render + utils) | **148 passed** |
| Admin `npm run test:integration` (real FastAPI + PostgreSQL, local storage and auth stand-ins) | **25 + 15 passed**, incl. a real GLB upload, publish, customer API, unpublish, delete |
| Admin `npm run lint` / `build` | clean / OK |
| 150-asset check (`test/custom_ar/prototype/catalogue_150_test.dart`, backend `test_model_3d.py`) | valid GLB, textured materials, category counts (100/50), the 20 named styles, sizes, byte-exact manifest, jaw morph on every beard, previews present, no duplicate geometry |
| Migration `20261222100000_custom_3d_models.sql` + rollback | applied/rolled back/re-applied on a **scratch** PostgreSQL only |

New test files: `backend/tests/{test_model_3d,test_admin_custom_3d}.py`, `mobile/test/custom_ar/prototype/{custom_ar_library,custom_ar_model_store,custom_ar_remote_engine,catalogue_150}_test.dart`,
`mobile/test/filters/explore_custom_test.dart`, extended camera/settings/explore tests, `admin/src/utils/model3d.test.js`, admin render + integration tests.
Existing settings tests were adjusted to scroll because the list grew (lazy list).

## 11. Builds and sizes (this machine, release builds are signed with the project's existing release config)

| Artifact | Size | Phase 4 (same flags) |
|---|---|---|
| Debug APK (arm64) | 369,249,425 B | 369,206,647 B |
| Release APK arm64-v8a (split) | 130,790,398 B | 128,680,993 B |
| Release APK armeabi-v7a (split) | 102,657,660 B | n/a |
| Release APK x86_64 (split) | 138,769,373 B | n/a |
| Release AAB | 187,568,286 B | n/a |
| iOS IPA | **not built** (no Xcode) | |

Largest native libs in the arm64 release APK: Snap Camera Kit 36.97 MB, MediaPipe tasks JNI 12.75 MB, Flutter 11.11 MB, app 10.16 MB, ML Kit
face 8.52 MB, LiteRt 5.94 MB, Filament JNI 3.15 MB. Bundled 3D models, thumbnails and fit data: about 26 MB uncompressed in assets (the 5
original beard GLBs are bundled only for the renderer's developer screen and the Phase 3 test; about 5 MB could be saved by not bundling them,
not done). The "size comparison without Snap" cannot be given because Camera Kit was not removed: its library alone is about 37 MB.

## 12. Snapchat Camera Kit: **not removed (pending)**

Conditions in the brief and their state: Android physical-device tests passing **(not done: no device)**; iOS implementation passing
applicable device tests **(not done: iOS renderer missing, no Xcode, no device)**; custom engine proven to work without Snap **(not proven)**.
Therefore nothing was removed and no backup patch was needed. Camera Kit, the 2D engine and their fallbacks are unchanged in behaviour.

## 13. Performance (>= 30 FPS target)

**Not measured on any real device.** The engine has an in-app developer overlay (fps, latency, memory) for exactly this; it must be run on
the target phones. Known risks to look at: 4x MSAA and alpha-blended double-sided hair cards (overdraw), CPU delegate for MediaPipe,
long sessions (thermal), first-load time of a 1-1.5 MB GLB. Emulator numbers (software GL) are not evidence.

## 14. Deployment safety

* The migration was written and tested only on a scratch PostgreSQL. **Not applied to Supabase staging or production** (none reachable here).
  Before production: back up, apply to staging, verify Storage buckets/RLS and the admin upload/publish flow there, then apply by hand.
* **Nothing is uploaded or published.** The import script is a dry run by default, refuses to apply without an explicit approval flag, creates
  inactive drafts only, and refuses `--publish` without `--only`.
* The customer API exposes a 3D model only when it is active, and never the storage path or the admin analysis (integration-tested).
* Production, Lens Groups, credentials and `snap.properties` / `key.properties` were not touched.

## 15. Realistic human previews, Snapchat-style carousel, Home section

**Rule: a preview is a thumbnail only.** The live effect is always the GLB of the same filter id, applied by the custom MediaPipe + Filament
engine. No picture is ever used as an effect.

**Images.** 10 photorealistic male portraits (front-facing, neutral, grey studio background, same framing) generated with the **Codex CLI's built-in
`image_gen` tool** (ChatGPT login already on this machine; no API key, no paid SDK added to the project). Sources (1254 px PNG, kept for
reproducibility): `lens_studio/previews/source/<id>.png`; shipped (512 px square WebP, 13-23 KB each): `mobile/assets/models/previews/<id>.webp`.
Each shows the real hairstyle/beard (hairstyles clean-shaven; beards with a neutral short haircut). They are AI-generated pictures of people who do
not exist and were checked by eye against the style names, but they are not renders of the GLBs, so colour/length can differ slightly from the 3D model
(for example the Classic Short portrait is darker than the brown model). The old mannequin JPGs in `assets/models/thumbs/` are untouched but no longer
referenced or bundled.

| Filter id | Preview (WebP) | 3D model applied |
|---|---|---|
| `custom3d:classic_short` | `previews/classic_short.webp` | `3d/classic_short.glb` |
| `custom3d:textured_crop` | `previews/textured_crop.webp` | `3d/textured_crop.glb` |
| `custom3d:side_part` | `previews/side_part.webp` | `3d/side_part.glb` |
| `custom3d:modern_quiff` | `previews/modern_quiff.webp` | `3d/modern_quiff.glb` |
| `custom3d:curly_top` | `previews/curly_top.webp` | `3d/curly_top.glb` |
| `custom3d:light_stubble` | `previews/light_stubble.webp` | `derived/light_stubble_jaw.glb` (from `3d/light_stubble.glb`) |
| `custom3d:short_boxed_beard` | `previews/short_boxed_beard.webp` | `derived/short_boxed_beard_jaw.glb` |
| `custom3d:full_beard` | `previews/full_beard.webp` | `derived/full_beard_jaw.glb` |
| `custom3d:goatee` | `previews/goatee.webp` | `derived/goatee_jaw.glb` |
| `custom3d:mustache` | `previews/mustache.webp` | `derived/mustache_jaw.glb` |

The mapping is generated by `lens_studio/tools/export_bundled.py` into `fit.json` (`thumbnail` next to `asset`, one id for both) and verified by
`test/custom_ar/prototype/preview_mapping_test.dart` (same id, files exist, no two share a picture, previews folder holds exactly these ten, 512x512
lossy WebP). A filter without a portrait gets no thumbnail (placeholder), never a mannequin.

**Camera.** The 3D carousel (`filter_browser.dart`) is a row of circular previews with the name below; the selected one is larger with a white ring;
BouncingScrollPhysics; a look chosen elsewhere (Explore Try On) scrolls into the middle. Camera, shutter, gallery and flip are unchanged; 3D AR and
2D Filters stay separate sources (3D AR is the default and listed first). Switching a filter never reopens the camera (tested).

**Explore.** Cards (preview, name, category, "3D AR" badge, Try On), search, chips All / Hairstyles / Beards / 3D AR / Legacy 2D Filters.
Try On opens the camera and applies exactly that model (test: tapping Full Beard fits `full_beard` once, tracking started once, a photo is saved).

**Home.** "Try Your New Look": up to 10 circular 3D previews with a See All that opens Explore. Hidden when the 3D engine cannot run or there are no
looks, so Home never shows an empty block. Tapping a look opens the camera with that model.

**Backend / admin.** The preview is `thumbnail_path` + `preview_path` (Supabase Storage bucket `filter-previews`), separate from `asset_path` (the
GLB). New: `PUT /admin/filters/{id}/preview-image` (raw PNG/JPEG/WebP up to 12 MB): crops to a square, writes 384 px and <=768 px WebP, swaps the
rows, then removes the old files; the model, its fit and the published state are untouched; re-measuring a model (`reprocess`) keeps an uploaded
portrait (`model_meta.thumbnail = human_preview`). The admin "Files" dialog of a 3D filter now has one "Preview photo" slot, and "Upload 3D model"
takes an optional preview photo. `backend/scripts/import_custom_catalogue.py --apply` uploads `lens_studio/previews/source/<id>.png` as the preview
of each draft it creates (still drafts only, nothing published). Unpublished filters stay hidden (existing rule, still tested).

**Performance / offline.** Bundled previews are app assets (no network). Downloaded filters' previews are fetched once by `PreviewImageStore`
(`<app support>/filter_previews/<sha1 of the URL without its signature>.webp`, atomic write, 2 MB cap, oldest removed beyond 400) and read from disk
afterwards, also offline and across restarts; the catalogue cache keeps the stable key. Loading is lazy inside each tile (a placeholder is shown
meanwhile and on failure), so it never delays camera start. Decoded at display size (`cacheWidth`).

## 16. Converting every existing 2D filter to 3D (audit and batch 1)

**Audit of the 2D catalogue in this repository** (`mobile/lib/features/filters/data/bundled_filters.dart`, `mobile/assets/filters/`):

| | Count |
|---|---|
| Bundled 2D filters | **15** (10 hairstyles, 5 beards) |
| Already had a 3D model (the ten originals, section 4) | 10 |
| Needed a new 3D model | **5**: Pompadour, Undercut, Slick Back, Wavy Medium, Long Layered |
| Published admin-uploaded 2D filters | **unknown: not auditable from here** (they live in the production Supabase database, which this work never touched; there is no seed data in the repo). One read-only call (`GET /admin/filters?provider=overlay_2d`) or the admin Filters page gives the exact number. Each one needs one 3D model and one portrait; they stay 2D until then. |

So **15 3D models cover every filter that is in the repository: 15 of 15 done in batch 1** (10 + 5). The admin-uploaded ones are a separate batch once their number and
pictures are known.

**Batch 1 (the five hairstyles).** Models were authored with the same Blender generator (strand cards on the reference head), not made from the
2D pictures; the 2D picture was only the visual reference for name, length and colour. Nothing is a picture on a plane. After comparing each
model with its 2D design and a Blender render:

| Filter | 3D model | Match to the 2D design |
|---|---|---|
| Undercut | generated | good: short sides, brown top |
| Slick Back | generated | good: black, combed flat back |
| Pompadour | generated | acceptable: black, volume swept up, but spikier and greyer than the smooth 2D shape |
| Wavy Medium | **re-tuned** (`IMPROVED_HAIR` in `catalog_specs.py`, built into `lens_studio/improved/`) | the first version was a dishevelled curly quiff, not a wavy medium cut; the rebuild is ear-covering medium hair with soft waves. Still stylised hair cards, not photoreal |
| Long Layered | generated | shoulder-length layered, but **brown** (the 2D design is blond) and it can reach the shoulders, which are not tracked |

Bundled as `mobile/assets/models/generated/<id>.glb` (the folder `assets/models/3d/` still holds exactly the ten untouched originals), with fit data in
`fit.json` (measured by the backend analyzer, all `ok`) and human portraits in `assets/models/previews/<id>.webp`. The portrait shows the style the
**3D model** has (so brown for Long Layered). Ids: 2D `bundled-<slug>`, 3D `custom3d:<slug>`; the 2D filters are all still there as the fallback
(Explore "Legacy 2D Filters", and the 2D camera source). Snapchat Camera Kit is untouched.

**Not verified (cannot be from here):** every model of this batch on a physical Android/iOS device (alignment, rotation, occlusion, FPS). None is
"production-ready"; they are ready to test. Long Layered and Wavy Medium need the closest look on a real face.

## 17. Remaining limitations / what the owner needs to do

1. Test the 10 filters on real Android phones (alignment on different faces, yaw/pitch/roll, glasses, low light, front and
   back camera, filter switching, photo capture, 5+ minute sessions, FPS/thermals) and report what looks wrong. I cannot do this.
2. Decide the iOS path (Filament for iOS is not implemented) and test on an iPhone.
3. Apply the migration on Supabase staging and walk the admin flow there.
4. After the test set is accepted, decide what to do with the 140 pre-generated models (review, regenerate weak ones, or delete). Nothing about
   them is published.
5. Remove Camera Kit only after 1-2 pass.
6. Pre-existing: `test/widget_test.dart` fails to compile (not related).
7. Section 15: the portraits are AI-generated and were not compared with a real device screen; check them on the phone and ask for any to be
   regenerated. Supabase upload of the previews happens only with the import script / admin panel and needs approval. Nothing was uploaded.
