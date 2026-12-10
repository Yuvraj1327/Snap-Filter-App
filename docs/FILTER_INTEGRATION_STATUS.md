# Filter Integration Status (Step 6)

_Last updated: 2026-12-10._

## Headline

| Measure | Count | Target |
|---|---|---|
| **AR filters integrated (render on a camera)** | **0** | 150 |
| Filter rows in any database | 0 | 150 |
| Filter asset files received from the client | 0 | 150 |
| AR SDK selected | **No** | 1 |

**No AR filter is integrated.** Thumbnails and database rows are not filters and are not counted. No
placeholder, sample or generated filter exists anywhere in this project, in the migrations, or in the
app. Evidence: the migrations seed no filter rows (`supabase/migrations/20261209100200_filters.sql`),
the repository contains no AR asset files, and no live Supabase project has been provisioned.

## Why it is 0

1. **No AR SDK has been selected** (see `AR_SDK_EVALUATION.md`). Without one nothing can render a
   filter on the camera image, and the asset format is undefined. The app ships `UnconfiguredArEngine`,
   which says so plainly and refuses to apply filters.
2. **No filter assets have been supplied.** A real filter is an authored AR effect.
3. **No Supabase project exists yet**, so there is nowhere to upload assets or register filters.

## What is built and works without any of the above

All of this is SDK-independent and tested against fakes (see `mobile/README.md`, "Filters and photography"). None of it
has been exercised with a real filter, because none exists.

| Area | State |
|---|---|
| Catalog API (`/categories`, `/filters`, `/filters/{id}/asset`) | Done in Step 3 (155+ backend tests) |
| Admin can register filters, upload assets, activate/deactivate | Backend done (Step 3); the admin screens are Step 9 |
| Mobile: categories, thumbnail browsing, loading/empty/error states | Done, widget-tested |
| Mobile: on-demand asset download, disk cache, version swap, eviction | Done, unit-tested |
| Mobile: real-time switching without restarting the camera, latest-tap-wins, 404 (disabled) handling | Done, controller-tested with a fake engine |
| Mobile: tracking loss and recovery state | Done (ML Kit); the visual reaction to it belongs to the SDK |
| Capture, EXIF/mirror correction, save to gallery, gallery picker | Done for **unfiltered** photos (see report for what was tested where) |
| Capture **with** a filter | **Blocked:** needs an engine that can composite. The app refuses to save rather than save an unfiltered image |

When an SDK is chosen, the remaining work is one `ArEngine` implementation (`applyFilter(filter, assetPath)`,
`composeCapture`, overlay) plus verifying each asset on devices.

## What the client must provide

### A. Decisions and accounts
1. **Which AR SDK** (Banuba, DeepAR, Snap Camera Kit, or the free 2D-sticker route with reduced quality),
   written approval of its licence cost (billed separately from the quotation), and the licence/client
   token or account access.
2. The **authoring tool** that goes with the SDK (Banuba Effect Studio, DeepAR Studio, Lens Studio...),
   or confirmation that we author the effects.
3. A **Supabase project** (URL, publishable key) for the app, and server-side credentials delivered
   to the backend environment only. The service-role key must never be given to the mobile app or
   the admin web app.
4. **Apple Developer account** and a physical iPhone, plus a physical Android phone: camera tracking and
   rendering must be verified on real devices (emulator cameras have no real face).

### B. For each of the 150 filters
| Item | Requirement |
|---|---|
| AR effect file | In the **chosen SDK's** native format (e.g. a DeepAR effect, a Banuba effect folder/archive, a Lens Studio lens), tested to load on that SDK's current version |
| Thumbnail | 1 image per filter, square, at least 512x512 px, PNG or JPEG |
| Preview image (optional) | Larger still, for the detail view |
| Name | Unique, 1-100 characters |
| Category | One of the agreed category names |
| Description | Optional, short |
| Display order | Number within its category |
| Rights | Written confirmation that the client owns or has licensed all artwork, fonts, sounds and any brand/character likeness inside the filter |
| Face requirements | Front-camera only, back-camera, or both; single-face or multi-face |

### C. Overall
* The final **list of categories** and their order.
* The **150 filter names** (a name list lets us track status per filter from day one).
* Any **minimum device** requirement (3D effects need modern phones).

## Per-filter tracking

`docs/filter_tracking_template.csv` has one column per lifecycle stage and **no rows**: rows are added
when the client names the filters. A filter moves through:

`not received` -> `asset received` -> `uploaded` -> `active in catalog` -> `renders on Android device`
-> `renders on iOS device`. Only the last two count as integrated.

Status today: all 150 slots are **not received**.

## Checking the real numbers

```bash
cd backend
python scripts/filter_integration_report.py --check-storage   # needs SUPABASE_DB_URL + service key (server side)
```

The script reads the live database (never inserts anything), reports rows, active filters, rows missing
an asset or thumbnail, and rows whose files are missing in storage. It reports
`integrated_ar_filters = 0` until an SDK is selected and refuses to treat database rows as rendered filters.
