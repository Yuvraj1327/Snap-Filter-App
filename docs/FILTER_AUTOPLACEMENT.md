# Automatic filter processing and alignment

_Written 2026-12-20. Scope: phases 3-5 of the "automatic filter generation and alignment" work. Phase 2 (generating
150 filter pictures) and phase 6 (publishing them) are **not done**; phase 7 (physical-device testing) is **not done**._

## What this delivers

An admin uploads one picture. Nothing else is entered.

```
Upload PNG/WebP  ->  automatic processing  ->  preview  ->  Publish
```

* The backend detects **hairstyle or beard**, trims the transparent padding, optimises the picture, draws the
  thumbnail and a preview on a standard face, and calculates the alignment (`placement`). The filter is created
  **inactive**; **Publish** is the existing enable step.
* The Flutter 2D engine places the picture by facial landmarks (forehead / nose anchors, face-width scale, head
  roll, a yaw/pitch mesh warp, jaw fitting for beards), smooths it with One Euro filters, and holds then fades it
  when the face leaves the frame.
* Nothing existing was replaced: the 15 bundled filters and every filter without `placement` keep the old layout, the
  Snap Camera Kit integration is untouched, and the manual admin form is still there ("Add manually").

**Status: built and unit-tested. Alignment quality on real faces is unverified until it is tested on a physical phone.**

## Data flow

```
Admin panel                FastAPI                                   Supabase
-----------                -------                                   --------
Upload filter  --raw PNG-> POST /admin/filters/auto
                            filter_imaging.process_filter_image
                              decode + validate (format, size, frames, alpha)
                              trim to alpha bounds, premultiplied downscale (<=1024 px)
                              filter_placement: kind + anchors + width reference
                              render thumbnail (256) + preview (640) on the template face
                            -> upload the UNTOUCHED picture first -> filter-originals   (private, never overwritten)
                            -> upload 3 WebP files ----------------> filter-assets / filter-previews
                            -> insert filter (inactive) + original_path/kind/placement/asset_meta -> public.filters
Preview + Publish --------> PATCH name/kind (only if edited), POST /enable
Flutter  <- GET /filters (kind, placement) + GET /filters/{id}/asset (the optimised WebP)
```

## Original and optimised files

Every automatic upload keeps **two generations of files**. They live in different buckets and are never mixed:

| What | Bucket (privacy) | Path | Written | Removed |
|---|---|---|---|---|
| **Original** (the exact bytes the admin uploaded, PNG or WebP) | `filter-originals` (private, 8 MiB, PNG/WebP only) | `<filter_id>/original-<token>.<png\|webp>` (stored in `filters.original_path`) | once, at upload | only when the filter is deleted |
| Optimised asset the app downloads | `filter-assets` (private, signed URLs) | `<filter_id>/asset-<token>.webp` (`asset_path`) | at upload and at every reprocess | replaced at reprocess; removed with the filter |
| Thumbnail / preview (drawn with the placement) | `filter-previews` | `<filter_id>/thumbnail-<token>.webp`, `<filter_id>/preview-<token>.webp` | same as the asset | same as the asset |

`<token>` is 8 random hex characters, so every run writes **new file names** and nothing is ever overwritten.

**Why the original is never overwritten, in layers:**

1. *Code:* only `auto_create_filter` writes an original, once, under a fresh name. `reprocess_filter` only reads it
   (`storage.download`). `original_path` is not a field of `FilterUpdate` (the API rejects it with 422), the PATCH path
   cleanup only touches asset/thumbnail/preview, and the failure cleanup removes only files created in that run.
2. *Storage client:* uploads send `x-upsert: false`, so Supabase refuses an existing key. The test double does the same
   (`tests/conftest.py`), which is what makes the "no overwrite" tests meaningful.
3. *Database / RLS (migration `20261220100000`):* `filter-originals` has an admin SELECT and admin INSERT policy and
   **no UPDATE or DELETE policy and no customer access**. Even a signed-in admin cannot change or delete an original through
   the client API; only the backend (service role) can, and it does so only when the filter is deleted.
   `filters_original_path_prefix` forces the path to start with the filter's id, and `filters_original_differs_from_asset`
   stops the original path from being the same as the optimised asset path.
   Tested in `supabase/tests/rls_filter_originals.sql`.

**Reprocessing** (`POST /api/v1/admin/filters/{id}/reprocess`, optional `?kind=hair|beard`): downloads the original, runs the
current analyzer, uploads new asset/thumbnail/preview, switches the row to them in one UPDATE, and only then removes the
*previous optimised files*. If anything fails, the files made by the failed run are removed and the filter is unchanged.
Name, category and availability are kept; a type that was confirmed by an admin (or that is live) is kept unless `kind` is
given. Filters created before this feature (no `original_path`) answer `422 no_original`: re-upload them.
Use it after improving the analyzer or to repair a filter whose placement became `invalid`.

## `placement` (schema v2)

All coordinates are fractions (0..1) of the optimised, tightly cropped picture.

| Field | Meaning |
|---|---|
| `v` | schema version (2); the app ignores any other version and uses the built-in layout |
| `kind`, `kind_confidence` | `hair` / `beard`; 1.0 when the admin corrected it |
| `aspect` | height / width of the picture |
| `anchor` | the point pinned to the face: hair = the fringe line over the middle of the forehead; beard = the top of the beard over the middle of the face |
| `ref_w`, `ref`, `target` | the picture is drawn `faceWidth * target / ref_w` wide. `ref_w` is the opening between side locks (`opening`), the mass width at the fringe (`mass`), or the widest part of a beard (`cheek`) |
| `style`, `chin_y`, `profile` | beards only: `full`/`goatee`/`moustache`; chin row; left/right beard edge at 8 rows (used to follow the jaw) |

The row also stores `asset_meta` (warnings, `needs_review`, source/asset sizes, and the placement computed for the *other*
kind, so a one-tap type correction needs no re-upload). Customers receive `kind` and `placement` only, never `asset_meta`.

## How the image is analysed, and the honest limits

Only Pillow is available (approved dependency; no NumPy / OpenCV / ML runtime). Everything is derived from a coarse
160-column **alpha mask** of the cropped picture.

* **Kind (hair vs beard)** is a weighted vote of silhouette cues: does the mass reach the bottom edge over the middle
  (a chin does; hair frames the face and leaves its middle open), does it narrow downwards, where is its mass, and is it
  a flat strip (moustache). The file name is a weak extra vote (it never overrides a clear silhouette). A confidence is
  reported; below 0.75 the admin sees "Please check the type" and can correct it with one dropdown.
* **Anchors** are measured from the mask: the fringe line is the end of the first solid run in the middle column band;
  the face opening is the median gap between left and right locks just below it; a beard's top is its first solid row
  over the middle, its width the widest row.

### Approaches considered for semantic detection

| Approach | Verdict |
|---|---|
| Alpha-mask geometry (used) | Needs nothing extra, instant, explainable; **not semantic**: it sees shapes, not "hair". |
| Zero-shot image classifier (CLIP-style, ONNX/torch) | Would give real semantic hair/beard detection, but means a 150 MB+ model and a heavy runtime dependency (not approved), and it still produces no anchors. **Not built.** Reasoned about, not benchmarked. If geometry proves too weak on the 150 real pictures, only `guess_kind` needs replacing. |
| Face detector run on a rendering | Only works when the picture contains a face; these are transparent hair/beard cut-outs. Rejected. |
| Trust the admin's category | Most reliable but violates "no manual configuration"; kept as the one-tap correction. |

### Validation (against the 15 bundled filters, the only pictures with ground truth)

The bundled pictures were drawn on a template face whose geometry is known, so the automatic result can be compared
with the hand-tuned layout (`backend/tests/test_filter_placement.py`, `docs/images/auto_alignment_vs_hand_tuned.png`).

| Check | Result |
|---|---|
| Kind detected with no name hint | 15 / 15 (**in-sample**: the cues and constants were tuned on these same 15; this is not an accuracy estimate) |
| Flagged for review | 1 (moustache, confidence 0.69; the flat-strip cue is the least certain) |
| Hair fringe line vs hand-tuned (face-box heights below the box top) | median 0.086, range 0.02-0.17 |
| Hair drawn width vs hand-tuned | median error 2-4%; worst 22% (`slick_back`), 18% (`side_part`) |
| Hair left/right offset | median < 3% of face width; worst 12% (`slick_back`) |
| Beard top vs hand-tuned | within 0.05 face heights of the nose line |
| Beard style | 5 / 5 (full, full, full, goatee, moustache) |
| Dart placement maths vs Python preview | identical (< 0.6 face units) for all 15 (`mobile/test/fixtures/filter_placements.json`) |

**What this does not show:** nothing here was tested on a picture from a different art style, on AI-generated pictures,
on a real face, or on a phone. Hair without side locks falls back to the `mass` reference, which none of the 15 uses
(its constant was calibrated by forcing the mode on the same 10 pictures; spread 1.00-1.20). Pictures that include skin,
a head or a background, hats, braids or buns hanging far from the head, and multi-part pictures will be mis-measured.

## Flutter placement v2 (2D engine only)

`placement_v2.dart`, `one_euro_filter.dart`, `overlay_ar_engine.dart`.

* **Landmarks, not just the box:** hair anchor = box top + 8.5% of its height at the face centre; beard anchor = 5% of
  the box height under the nose base, centred on the mouth. Width from the face's frontal width.
* **Roll** from the eye line, applied about the face centre.
* **Yaw (head turn):** magnitude from ML Kit's angle, **sign from where the nose sits between the eyes** (so it does not
  depend on how ML Kit signs its angle or on mirroring). The picture is wrapped around a head-sized cylinder as a
  10x8 triangle mesh drawn with `drawVertices`: the far side foreshortens and the picture shifts the way a skull does.
  The face width is corrected for the box narrowing when turned. **Pitch** only shortens the picture slightly.
* **Jaw fitting (beards):** each of 8 rows is stretched towards the tracked face outline, only 35% of the way and within
  0.92-1.08. This strength is a guess and is unverified.
* **Smoothing:** One Euro filters per value, plus an 80 ms glide between tracker updates.
* **Out of frame:** a face with under half its box inside the image counts as gone. The picture is held 250 ms
  (blinks, missed frames) and then fades over 200 ms; when the face returns after an absence it appears in place.
  A photo is never composed with a faded/absent overlay (it is reported instead, as before).
* The same mesh is used for the live preview and for the saved photo.

### Limits that remain
* One flat front-facing picture cannot become 3D: expect it to hold up to roughly 30-40 degrees of turn, not more; a
  profile view will look wrong. There is no occlusion (hair is never hidden behind an ear or the neck).
* One face only. The detector runs at 10-15 fps in "fast" mode, so quick movement lags by a frame or two.
* The face template (box 1000 x 1300, eyes at 40% of the height...) is what the bundled art assumes ML Kit boxes look
  like; real ML Kit boxes were never measured against it.
* Snap Camera Kit Lenses are separate: they do their own tracking and do not use this.

## API and schema changes

* Migration `supabase/migrations/20261220100000_filter_placement.sql`: `filters.original_path`, `kind`, `placement`,
  `asset_meta` (nullable, additive), five CHECK constraints, the private `filter-originals` bucket and its two
  admin-only policies. Nothing existing is altered. Rollback: `supabase/rollback/20261220100000_filter_placement_down.sql`.
* `POST /admin/filters/{id}/reprocess` (see above). Admin filter responses gain `original_path` and `placement_status`.
* `POST /api/v1/admin/filters/auto?filename=&name=&kind=` (raw PNG/WebP body, admin only, 8 MB cap, 413/422 with stable
  codes: `empty_file`, `not_an_image`, `unsupported_format`, `no_transparency`, `animated_image`, `image_too_large`,
  `image_too_small`, `picture_too_sparse`, `empty_picture`, `corrupt_image`, `file_too_large`).
* `PATCH /admin/filters/{id}` accepts `kind`: swaps to the other placement, redraws the thumbnail and preview, moves the
  filter to the matching category (unless a category is also sent).
* Customer `GET /filters` items gain `kind` and `placement` (null for older filters). `original_path` and `asset_meta` are
  never sent to customers. A placement that fails validation is dropped from the response (and logged) so the app falls back
  to its built-in layout.
* New backend dependency: `pillow==13.0.0`. New storage methods: `upload`, `download` (server side only).
* Categories: the detected kind picks an existing category whose name contains "hair"/"beard", else creates
  "Hairstyles" / "Beards".

## Validation of placement metadata and uncertain types

`filter_placement.validate_placement(p)` returns the reasons a record is unusable (empty list = fine). It enforces the
same ranges as the app's `FilterPlacement.tryParse` (`v == 2`, `kind`, `aspect` 0.05-20, `anchor` in 0-1, `ref_w` 0.05-1.5,
`target` 0.1-2.5, plus `ref`, `kind_confidence`, and for beards `style`, `chin_y` and an 8-row `profile`), rejects NaN/inf and
booleans, and is cross-checked against the app on 19 shared cases (`mobile/test/fixtures/placement_validation_cases.json`).
It is applied in four places:

| Where | What happens |
|---|---|
| Upload / reprocess (`process_filter_image`) | an invalid generated placement is refused: `422 placement_invalid`, nothing stored |
| `POST /enable` | a filter with a placement (or any automatic filter) whose placement is missing/invalid: `422 placement_invalid` |
| `POST /enable` | a filter whose type is still **unconfirmed**: `422 kind_not_confirmed` |
| Customer list / detail | an invalid placement is not sent (logged as a warning); the app uses its built-in layout |

**Low-confidence classification.** If the hair/beard guess scores below 0.75 (and the admin did not force a type), the upload
is flagged (`asset_meta.needs_review`, `placement_status: "needs_review"`, warning text) and **cannot be published** until a
person confirms the type: in the admin modal by ticking "I checked the type" (Publish stays disabled until then), through the
API by sending `PATCH {kind: <the same kind>}` (confirm) or a different kind (correct, which also swaps the placement and
redraws the previews). Either way `kind_overridden` is recorded so a reprocess keeps the decision. The filters table shows
"Check type" / "Placement invalid" badges. `placement_status` is `none` for hand-made filters (the gates do not apply to them).

## Files

Backend: `app/services/filter_placement.py` (analysis), `filter_imaging.py` (processing, previews), `admin_catalog.py`,
`app/api/v1/endpoints/admin/catalog.py`, `app/integrations/storage.py`, `scripts/export_placement_fixture.py`,
`scripts/render_alignment_report.py`, `tests/test_filter_placement.py`, `tests/test_admin_auto_filter.py`, `tests/test_filter_originals.py`.
Supabase: `migrations/20261220100000_filter_placement.sql`, `rollback/20261220100000_filter_placement_down.sql`,
`tests/staging_migration_check.sh`, `tests/rls_filter_originals.sql`.
Admin: `components/AutoFilterUpload.jsx`, `pages/FiltersPage.jsx`, `services/filtersService.js`, `services/apiClient.js`,
`utils/autoFilter.js` (+ tests).
Flutter: `camera/domain/filter_placement.dart`, `camera/ar/placement_v2.dart`, `camera/ar/one_euro_filter.dart`,
`camera/ar/overlay_ar_engine.dart`, `models/filter_models.dart`, `camera/domain/{ar,face}_models.dart`,
`camera/data/mlkit_face_tracker.dart` (face outline), `filters/presentation/filter_browser.dart`.

## Staging migration procedure

The migration has **not been applied to any real database**. Do it in this order and stop at the first failure.

1. **Rehearsal on a throwaway local PostgreSQL** (no credentials, safe anywhere; needs `psql` and a local server such as
   `brew install postgresql@16`):
   `./supabase/tests/staging_migration_check.sh`
   It builds the schema from all earlier migrations, seeds filters, applies the new migration, proves existing rows are
   unchanged, the constraints reject bad values, the originals bucket is private/8 MiB/admin-only with no update/delete,
   `verify_schema.sql` and both RLS suites pass, then runs the rollback (data intact) and re-applies the migration.
2. **Real staging database** (a Supabase project that is NOT production, backed up first):
   `STAGING_DB_URL='<staging connection string>' I_CONFIRM_THIS_IS_STAGING=<staging db host> ./supabase/tests/staging_migration_check.sh --staging`
   It refuses to run unless the confirmation equals the host in the URL, never reads `backend/.env`, applies the migration in a
   single transaction, verifies the result, is idempotent ("already applied" exits 0) and prints the rollback command.
   Then point a staging copy of the backend at it and run: upload one picture, check the original appears in
   `filter-originals`, reprocess it, publish it, confirm the original's bytes are unchanged.
3. **Rollback if needed:** `psql "$STAGING_DB_URL" -f supabase/rollback/20261220100000_filter_placement_down.sql`
   (drops policies, constraints and columns, deletes the bucket only if it is empty, one transaction).
4. **Production:** apply by hand, after staging passed, with a backup and in a maintenance window, **before** deploying the
   backend that selects the new columns. Nothing in this repository does that automatically.

**What was actually run so far (2026-12-20):** step 1 passed on a local throwaway PostgreSQL 16, and the `--staging` mode was
exercised against another disposable local cluster (wrong or missing confirmation: exit 2; correct: applied and verified;
second run: "already applied"). No real Supabase staging project was available, so step 2 against real Supabase has not been done.
Differences a real project can still show: the `storage` schema is Supabase's own (the repo's shim imitates it), and
extensions/roles can differ. That is exactly what step 2 is for.

## Test and build results (2026-12-20)

| Check | Result |
|---|---|
| Backend `pytest` (real PostgreSQL) | 385 passed (295 before this feature; 90 new) |
| Backend `ruff` | clean |
| Admin `npm test` | 139 passed; `oxlint` clean; `vite build` ok |
| `flutter analyze` | 2 issues, both pre-existing (`routing/app_router.dart` lint, stale `test/widget_test.dart`) |
| `flutter test` | 697 passed, 17 skipped (need `E2E_API_BASE_URL`), 1 failed to load (`test/widget_test.dart`, stale `MyApp`, pre-existing, untouched) |
| Android debug build (`flutter build apk --debug`, JDK 17) | succeeded |
| `supabase/tests/staging_migration_check.sh` (local throwaway PostgreSQL) | passed, including rollback and re-apply |
| Bundled filters unchanged | `git diff HEAD` on `mobile/assets`, `mobile/android`, `mobile/ios`, `features/filters/data` and the Camera Kit engine/bridge/service files is empty; `test/filters/bundled_filters_unchanged_test.dart` pins all 30 bundled pictures byte for byte, `placement == null` and the two hand-tuned fits |
| Physical device | **not done** |

## Not done / next

1. Test front, left, right and tilted heads on a physical Android phone with 5 hairstyles and 5 beards; tune
   `hairlineBelowBoxTop`, `beardTopBelowNose`, `jawFitStrength` and the targets from real results. Until then this is not production-ready.
2. Phase 2: the 150 original pictures (no image-generation tool was available; none were made, no placeholders).
3. Phase 6: a script to upload them through `POST /admin/filters/auto` and publish. Nothing was uploaded or replaced in any catalogue.
4. Run the migration on a **real staging** project (procedure above), then production, before deploying the backend: the
   customer filter queries select the new columns.
5. The analyzer's accuracy figures are in-sample (tuned on the same 15 pictures); expect more "needs review" on new art.
