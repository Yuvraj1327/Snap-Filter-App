# New Looks: 15 bundled hairstyle and beard filters

Ten hairstyles and five beards ship inside the app and run on the **existing 2D overlay engine**
(`OverlayArEngine`: ML Kit face tracking + a transparent picture placed on the face). They need no
network, no API call, no SDK licence and no paid dependency.

![Preview of the 15 filters on the template face](images/new_looks_15_filters.png)

*The preview is rendered by the same placement code the app uses, on a simple vector avatar. It is not a
photo of a real person.*

## The filters

| # | Category | Name | Overlay (WebP, transparent) | Thumbnail | Placement |
|---|----------|------|-----------------------------|-----------|-----------|
| 1 | Hairstyles | Classic Short | `assets/filters/hairstyles/classic_short.webp` | `assets/filters/thumbs/classic_short.webp` | default |
| 2 | Hairstyles | Textured Crop | `assets/filters/hairstyles/textured_crop.webp` | `assets/filters/thumbs/textured_crop.webp` | default |
| 3 | Hairstyles | Side Part | `assets/filters/hairstyles/side_part.webp` | `assets/filters/thumbs/side_part.webp` | default |
| 4 | Hairstyles | Modern Quiff | `assets/filters/hairstyles/modern_quiff.webp` | `assets/filters/thumbs/modern_quiff.webp` | default |
| 5 | Hairstyles | Pompadour | `assets/filters/hairstyles/pompadour.webp` | `assets/filters/thumbs/pompadour.webp` | default |
| 6 | Hairstyles | Undercut | `assets/filters/hairstyles/undercut.webp` | `assets/filters/thumbs/undercut.webp` | default |
| 7 | Hairstyles | Slick Back | `assets/filters/hairstyles/slick_back.webp` | `assets/filters/thumbs/slick_back.webp` | default |
| 8 | Hairstyles | Curly Top | `assets/filters/hairstyles/curly_top.webp` | `assets/filters/thumbs/curly_top.webp` | default |
| 9 | Hairstyles | Wavy Medium | `assets/filters/hairstyles/wavy_medium.webp` | `assets/filters/thumbs/wavy_medium.webp` | `edge: 0.62` |
| 10 | Hairstyles | Long Layered | `assets/filters/hairstyles/long_layered.webp` | `assets/filters/thumbs/long_layered.webp` | `edge: 1.12` |
| 11 | Beards | Light Stubble | `assets/filters/beards/light_stubble.webp` | `assets/filters/thumbs/light_stubble.webp` | default |
| 12 | Beards | Short Boxed Beard | `assets/filters/beards/short_boxed_beard.webp` | `assets/filters/thumbs/short_boxed_beard.webp` | default |
| 13 | Beards | Full Beard | `assets/filters/beards/full_beard.webp` | `assets/filters/thumbs/full_beard.webp` | default |
| 14 | Beards | Goatee | `assets/filters/beards/goatee.webp` | `assets/filters/thumbs/goatee.webp` | default |
| 15 | Beards | Mustache | `assets/filters/beards/mustache.webp` | `assets/filters/thumbs/mustache.webp` | default |

All 30 files are declared in `mobile/pubspec.yaml` (the three folders) and total about 0.5 MB. Hairstyles are
900 px wide, beards 550 px wide, thumbnails 192 × 192; every overlay is a different picture with a transparent
background. The catalogue is `lib/features/filters/data/bundled_filters.dart`; ids are `bundled-<file name>`.

## How the filters appear in the app

* The camera's existing filter panel (`FilterBrowser`) now has **Hairstyles** and **Beards** chips next to
  *All* and the categories from the API. *All* lists the 15 first, then API filters. Each tile shows the
  bundled thumbnail and the name.
* Tapping a tile applies it at once; tapping another replaces it (the engine holds one picture); the
  existing **None** tile (first in the strip) removes it. Photo capture composes the selected picture
  onto the photo exactly as before (`composeCapture`).
* If the API cannot be reached, the 15 filters and their two chips still show. With a reachable API, API
  filters are listed after them; an API category with the same name as a bundled one is folded into it.
* Home / Explore screens are unchanged and still list API filters only.

## How positioning works

The tracker (ML Kit) gives a face box, eye / nose / mouth points and a roll angle for the biggest face.
`placeOverlay` (`lib/features/camera/ar/overlay_placement.dart`) derives the picture's size, centre and tilt:

* **Hairstyles** use the head: width = 1.5 × face-box width, centred on the box, and the picture's bottom edge
  sits at the brow line (`box.top + 0.32 × face height`). The long styles carry an `OverlayFit(edge: …)` so
  that the picture hangs lower (the bottom edge is 0.62 / 1.12 × face height below the top of the box).
* **Beards** use the lower face: width = 1.1 × face-box width, top edge 3 % of the face height under the
  nose base, centred on the middle of the mouth corners.
* The whole placement is rotated about the face centre by the angle of the eye line (the tracker's roll is the
  fallback when no eyes are found), so it follows head tilt. Position and size follow the face box every frame;
  the overlay glides between tracker updates and mirrors for the front camera.
* The artwork is drawn on one "template face" (1000 × 1300 units; eyes at y = 520, brows ≈ 400–425, nose
  base 845, mouth 1014) and the hair fringes stop above the brows. Beards keep an oval around the lips clear.
  Automated tests place every picture on that template and check that no hairstyle covers the eyes, eyebrows,
  cheeks or mouth, and that no beard covers the lips.
* No face in view: nothing is drawn, and a photo taken then is reported as "filter not applied" instead of
  being saved as filtered.

## Original vector prototypes, not licensed assets

The pictures are original: they are generated by code in `mobile/tool/filter_art/` (Flutter `dart:ui` vector
drawing: smooth outlines, gradients, seeded strand and dot textures; a fixed seed makes the output
reproducible). No photographs, stock art, scraped images or third-party artwork were used.

They are **prototypes**. They read as stylised hair and beards, but they are not photorealistic and not
production quality: there are no individual hair strands you could mistake for a photo, edges are soft shapes,
and every style is drawn in one fixed colour. Before launch, a designer should replace them with licensed or
commissioned art; that only needs new WebP files at the same paths (and, if a picture is drawn on a different
template, an `OverlayFit`). To regenerate the prototypes:

```bash
cd mobile && tool/build_filter_assets.sh   # needs cwebp (brew install webp)
```

## Offline support

Everything is a Flutter asset: overlays are read with `rootBundle` through the `asset:` path prefix
(`BundledFilterAssetLoader`), thumbnails with `Image.asset`. Applying one makes no network request and does
not use the filter cache. There are no external URLs and no runtime API calls for these 15 filters.

## Limits of the 2D tracking

* It is a flat picture on a flat tracker box: **no 3D tracking** and no hair or beard physics.
* Turning the head (yaw / pitch) is not followed: the picture keeps facing the camera and only moves, scales
  and tilts with the face. Strong side views will look wrong.
* The picture is not occluded by hands or glasses, and it does not match the user's hair colour or skin tone.
* A hairstyle is drawn *over* the user's real hair; it does not hide it. Wearing a hat or big hair shows both.
* The face box and landmarks of ML Kit are approximate and jitter slightly; faces that are not like the
  template (very long / round faces) will see the hairline and beard line off by some percent.
* One face is followed (the biggest).
* The art was checked only against the template face and by automated pixel tests; it has not been judged on a
  real camera feed on a device.

## Build and test results

Run from `mobile/` (Flutter 3.38.6, JDK 17 for Gradle):

| Check | Result |
|-------|--------|
| `flutter analyze` | no new issues (2 existing: `unnecessary_import` in `app_router.dart`, and `test/widget_test.dart`: `MyApp` is not a class, the untouched Flutter template) |
| `flutter test` (whole suite) | 628 passed, 17 skipped, 1 failed: the same pre-existing `test/widget_test.dart` template test that fails without these changes |
| New: `test/filters/bundled_filters_test.dart` | 64 tests: the 15 entries (names, order, categories, anchors, unique ids / files / pictures), real transparent WebP files and sizes, `pubspec.yaml`, eye / brow / cheek / lip clearance on the template face, the asset loader, the category and list providers (merge, offline, API-only categories), and the real `OverlayArEngine` composing each of the 15 onto a photo (also switching, reset, missing file, no face) |
| New: `test/camera/bundled_filters_ui_test.dart` | 7 widget tests on the camera screen: 15 tiles with names and bundled thumbnails, Hairstyles / Beards chips, selecting each filter, switching, the None / reset tile, offline, API filters unchanged |
| `./gradlew :app:assembleDebug` | succeeded; the APK contains the 30 files under `assets/flutter_assets/assets/filters/` |

Existing camera tests keep their old behaviour because the test rig (`CameraTestRig`) passes an empty bundled
list unless a test asks for the 15.
