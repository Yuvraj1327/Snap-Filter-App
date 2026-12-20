# Unified Explore library (2D filters, Snap Lenses, 3D Lenses)

**Status (2026-12-20): built and unit/widget-tested with fakes. Not yet run on a phone.** Switching between the two camera engines
in a live camera session, and every Lens, can only be confirmed on a physical device.

## The three sources stay separate

| Badge | Source | Engine | What identifies it | Where it comes from |
|---|---|---|---|---|
| **2D Filter** | transparent PNG/WebP (admin upload via the existing workflow, plus the 15 bundled) | the app's 2D overlay engine + placement metadata | `filters.id`, `asset_path`, `placement` | catalogue (`provider = overlay_2d`) and `bundled_filters.dart` |
| **Snap AR** | a Lens from a Lens Group (Snap's demo Lenses or our own) | Snap Camera Kit | **Lens id + Lens Group id** | catalogue (`provider = snap_lens`) and Lenses the camera has loaded before |
| **3D AR** | an original 3D hairstyle/beard **published as a Lens** | Snap Camera Kit | Lens id + Lens Group id | catalogue (`provider = model_3d`) |

A raw GLB is never sent to Camera Kit: a 3D look only exists for customers once it is a published Lens whose ids are registered.
A 3D model without a Lens stays a draft (`is_active = false`) and the customer API never returns it.

## Catalogue (backend + database)

Migration `supabase/migrations/20261221100000_filter_provider.sql` (additive; rollback in `supabase/rollback/20261221100000_filter_provider_down.sql`,
tested in `backend/tests/test_filter_providers.py`):

* `filters.provider` (`overlay_2d` default, `snap_lens`, `model_3d`), `filters.lens_id`, `filters.lens_group_id`.
* CHECKs: valid provider; the two Lens ids come together; a 2D filter has no Lens; a live Lens filter has its ids.
  The old rule "a live filter needs asset + thumbnail" now applies to 2D filters only (a Lens has no picture).
* Existing rows become `overlay_2d` with null Lens ids: nothing existing changes.

API: `FilterCreate`/`FilterUpdate`/`AdminFilterOut`/customer `FilterSummary` carry `provider`, `lens_id`, `lens_group_id`.
`POST /admin/filters/{id}/enable` for a Lens filter needs the ids (`422 lens_not_set`); for 2D it still needs the picture.
The customer list returns active filters only, so unpublished entries are invisible to the app. IDs are `[A-Za-z0-9._-]{1,100}`.

**Registering a Lens today:** `POST /api/v1/admin/filters` with `{category_id, name, provider: "snap_lens"|"model_3d", lens_id, lens_group_id}`,
optionally upload a thumbnail with the existing upload-URL endpoint, then enable it. There is **no admin-panel form for this yet** (the
existing upload workflow is untouched).

## App

* **Explore** (`/explore`, the existing tab): search box, chips All / Hairstyles / Beards / Snap Lenses, cards with thumbnail, name, category,
  source badge and **Try On**. Browsing never opens the camera. A Home shortcut (`?category=<id>`) selects the matching chip.
  Search matches name, category and source label (every word).
* **Library assembly** (`explore_providers.dart`, `buildExploreLibrary`): bundled 2D + catalogue 2D + catalogue Lenses + Lenses the camera
  loaded before (remembered locally: Camera Kit can only list Lenses inside a live session, so Explore cannot ask for them itself;
  the first run shows them only after the camera has been opened once). A catalogue Lens replaces the same remembered Lens.
  Snap/3D entries are listed **only when Camera Kit is available** on the device (configured token, Android), so every card works.
* **Category rule:** backend `kind` (hair/beard), else words in the category/name, else (Lenses) "Snap Lenses". A 2D filter that fits none
  is only under All.
* **Try On** opens the camera (`/camera`, `extra: TryOnRequest`). The controller picks the engine **before opening anything**:
  2D filter -> the Flutter camera + 2D overlay engine (even when Camera Kit is available); Snap/3D Lens -> Camera Kit with
  `applyLens(lensId, lensGroupId)`. A Lens request where Camera Kit is unavailable keeps the 2D camera and shows a notice.
  Only one camera session ever exists (the other is closed first), unchanged from before.
* **In the camera:** the filter panel gets a **2D Filters | Snap AR** switch (only where Camera Kit is available). Switching closes one
  camera and opens the other; the selected filter is cleared (it means nothing to the other engine). The chosen engine survives camera
  flips and background trips. Without a request the camera still defaults to Camera Kit, as before.
  Before this change a phone with Camera Kit could not reach the 2D filters at all.

## Tests

Backend `tests/test_filter_providers.py` (12): defaults, snap/3D publishing and visibility, drafts hidden, validation, DB constraints, rollback.
Flutter `test/filters/explore_test.dart` (19): sources/badges, ids, categories, search, drafts, Kit-unavailable, Try On provider selection
(2D engine vs Camera Kit with the right Lens id + group), Lens cache. `test/camera/camera_kit_test.dart`: engine selection, the switch, one
camera at a time. `test/home/home_screen_test.dart` was updated for the new Explore.

## Not done / limits

* Nothing was run on a device: the engine switch inside a live camera, thumbnails of real Lenses and capture in each mode are unverified.
* No Lens exists for the 3D models yet (Lens Studio work, see `lens_studio/README.md`), so no "3D AR" card appears until one is registered.
* No admin-panel UI to register a Lens (API only).
* Lens thumbnails from Snap (`iconUrl`) are Snap-served URLs and may expire; Explore shows a placeholder if one fails.
* The migration was verified on a local throwaway PostgreSQL only; apply it to staging first (see `FILTER_AUTOPLACEMENT.md`, "Staging migration procedure").
