import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/camera/ar/overlay_ar_engine.dart';
import 'package:snap_filter_app/features/camera/ar/overlay_placement.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';
import 'package:snap_filter_app/features/filters/application/filter_providers.dart';
import 'package:snap_filter_app/features/filters/data/bundled_filters.dart';
import 'package:snap_filter_app/models/filter_models.dart';

import '../camera/camera_fakes.dart';

/// The face the overlays are drawn for, in the same units as the art (see tool/filter_art/art_kit.dart).
const _template = TrackedFace(
  boundingBox: Rect.fromLTWH(-500, 0, 1000, 1300),
  points: {
    FacePoint.leftEye: Offset(175, 520),
    FacePoint.rightEye: Offset(-175, 520),
    FacePoint.noseBase: Offset(0, 845),
    FacePoint.leftMouth: Offset(135, 1014),
    FacePoint.rightMouth: Offset(-135, 1014),
  },
);

img.Image _load(String path) {
  final image = img.decodeWebP(File(path).readAsBytesSync());
  expect(image, isNotNull, reason: '$path must be a decodable WebP');
  return image!;
}

/// Face-unit rectangle -> how many pixels of [image] (placed on the template face) are opaque inside it.
({int opaque, int total}) _coverage(BundledFilter f, Rect region, {int alphaMin = 40}) {
  final image = _load(f.assetPath);
  final place = placeOverlay(
    _template,
    f.isBeard ? OverlayAnchor.beard : OverlayAnchor.hair,
    image.height / image.width,
    fit: f.fit,
  );
  final left = place.center.dx - place.width / 2;
  final top = place.center.dy - place.height / 2;
  var opaque = 0;
  var total = 0;
  final step = place.width / image.width;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final fx = left + (x + 0.5) * step;
      final fy = top + (y + 0.5) * step;
      if (!region.contains(Offset(fx, fy))) continue;
      total++;
      if (image.getPixel(x, y).a > alphaMin) opaque++;
    }
  }
  return (opaque: opaque, total: total);
}

void main() {
  final hair = bundledFilters.where((f) => !f.isBeard).toList();
  final beards = bundledFilters.where((f) => f.isBeard).toList();

  group('the catalogue', () {
    test('has the 10 hairstyles and 5 beards that were asked for, in order', () {
      expect(hair.map((f) => f.name), [
        'Classic Short', 'Textured Crop', 'Side Part', 'Modern Quiff', 'Pompadour',
        'Undercut', 'Slick Back', 'Curly Top', 'Wavy Medium', 'Long Layered',
      ]);
      expect(beards.map((f) => f.name), ['Light Stubble', 'Short Boxed Beard', 'Full Beard', 'Goatee', 'Mustache']);
      expect(bundledFilters, hasLength(15));
    });

    test('ids, overlay files and thumbnails are all unique', () {
      expect({for (final f in bundledFilters) f.id}, hasLength(15));
      expect({for (final f in bundledFilters) f.assetPath}, hasLength(15));
      expect({for (final f in bundledFilters) f.thumbnailAssetPath}, hasLength(15));
    });

    test('hairstyles sit on the head and beards on the lower face', () {
      for (final f in hair) {
        expect(overlayAnchorFor(categoryName: f.categoryName, name: f.name), OverlayAnchor.hair, reason: f.name);
        expect(f.categoryName, 'Hairstyles');
      }
      for (final f in beards) {
        expect(overlayAnchorFor(categoryName: f.categoryName, name: f.name), OverlayAnchor.beard, reason: f.name);
        expect(f.categoryName, 'Beards');
      }
    });

    test('there are two categories, Hairstyles and Beards, with the right counts', () {
      final cats = bundledCategories(bundledFilters);
      expect(cats.map((c) => c.name), ['Hairstyles', 'Beards']);
      expect(cats.map((c) => c.filterCount), [10, 5]);
      expect(bundledCategories(const []), isEmpty);
    });

    test('toSummary / toArFilter carry the id, category, thumbnail and placement', () {
      final wavy = bundledFilters.firstWhere((f) => f.slug == 'wavy_medium');
      final summary = wavy.toSummary();
      expect(summary.id, 'bundled-wavy_medium');
      expect(summary.thumbnailAsset, 'assets/filters/thumbs/wavy_medium.webp');
      expect(summary.thumbnailUrl, isNull);
      final ar = wavy.toArFilter();
      expect(ar.id, wavy.id);
      expect(ar.fit, const OverlayFit(edge: 0.62));
      expect(bundledFilters.firstWhere((f) => f.slug == 'classic_short').toArFilter().fit, isNull);
    });
  });

  group('the bundled pictures', () {
    for (final f in bundledFilters) {
      test('${f.name}: a real, transparent, small WebP with its own thumbnail', () {
        final file = File(f.assetPath);
        expect(file.existsSync(), isTrue, reason: f.assetPath);
        expect(file.lengthSync(), inInclusiveRange(2000, 150 * 1024), reason: 'mobile-sized, not empty');

        final image = _load(f.assetPath);
        expect(image.width, f.isBeard ? 550 : 900);
        expect(image.hasAlpha, isTrue);
        // Transparent corners (not a rectangle) and a real amount of drawing (not empty).
        for (final corner in [(0, 0), (image.width - 1, 0)]) {
          expect(image.getPixel(corner.$1, corner.$2).a, 0, reason: 'corner must be transparent');
        }
        var opaque = 0;
        for (final p in image) {
          if (p.a > 200) opaque++;
        }
        final share = opaque / (image.width * image.height);
        expect(share, inInclusiveRange(f.slug == 'light_stubble' ? 0.02 : 0.04, 0.8), reason: 'share of solid pixels');

        final thumb = _load(f.thumbnailAssetPath);
        expect((thumb.width, thumb.height), (192, 192));
        expect(File(f.thumbnailAssetPath).lengthSync(), lessThan(20 * 1024));
      });
    }

    test('no two filters share the same picture', () {
      final hashes = {
        for (final f in bundledFilters) f.slug: Object.hashAll(_load(f.assetPath).getBytes()),
      };
      expect(hashes.values.toSet(), hasLength(15));
    });

    test('the whole bundle is small enough for a phone', () {
      final total = [
        for (final f in bundledFilters) ...[File(f.assetPath).lengthSync(), File(f.thumbnailAssetPath).lengthSync()],
      ].reduce((a, b) => a + b);
      expect(total, lessThan(1024 * 1024));
    });

    test('pubspec declares the three folders', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final dir in ['assets/filters/hairstyles/', 'assets/filters/beards/', 'assets/filters/thumbs/']) {
        expect(pubspec, contains('- $dir'));
      }
    });
  });

  group('alignment on the template face', () {
    for (final f in hair) {
      test('${f.name} covers the head but not the eyes or eyebrows', () {
        final top = _coverage(f, const Rect.fromLTRB(-300, -250, 300, 0));
        expect(top.opaque / top.total, greaterThan(0.3), reason: 'hair above the forehead');
        // Eyebrows and eyes: x within +-290, y 380..560.
        final eyes = _coverage(f, const Rect.fromLTRB(-290, 380, 290, 560));
        expect(eyes.opaque, 0, reason: 'hair must not cover the eyes or eyebrows');
        // And none over the middle of the face below the eyes (cheeks, nose, mouth): long hair hangs beside it.
        final lower = _coverage(f, const Rect.fromLTRB(-380, 560, 380, 1300));
        expect(lower.opaque, 0, reason: 'hair must not cover the cheeks or mouth');
      });
    }

    for (final f in beards) {
      test('${f.name} covers the lower face but not the eyes, nose or lips', () {
        final jaw = _coverage(f, const Rect.fromLTRB(-420, 884, 420, 1400));
        expect(jaw.opaque / jaw.total, greaterThan(f.slug == 'light_stubble' ? 0.02 : 0.05));
        final eyes = _coverage(f, const Rect.fromLTRB(-420, 300, 420, 880));
        expect(eyes.total == 0 || eyes.opaque == 0, isTrue, reason: 'nothing above the nose base');
        // The lips: a small box around the mouth must stay clear.
        final lips = _coverage(f, const Rect.fromLTRB(-100, 1000, 100, 1030), alphaMin: 80);
        expect(lips.opaque / lips.total, lessThan(0.02), reason: 'the mouth must stay visible');
      });
    }
  });

  group('the asset loader', () {
    test('bundled filters resolve to their app-bundle picture, without touching the network', () async {
      final fallback = FakeFilterLoader();
      final loader = BundledFilterAssetLoader(bundledFilters, fallback);
      for (final f in bundledFilters) {
        expect(await loader.assetPathFor(f.toArFilter()), 'asset:${f.assetPath}');
      }
      expect(fallback.requested, isEmpty);
    });

    test('other filters still come from the API loader', () async {
      final fallback = FakeFilterLoader();
      final loader = BundledFilterAssetLoader(bundledFilters, fallback);
      expect(await loader.assetPathFor(const ArFilter(id: 'api-1', name: 'Glasses')), '/cache/api-1.asset');
      expect(fallback.requested, ['api-1']);
    });
  });

  group('the camera browser lists', () {
    late FakeFilterRepository catalog;

    ProviderContainer container({List<BundledFilter> bundled = bundledFilters}) {
      final c = ProviderContainer(retry: (_, _) => null, overrides: [
        filterRepositoryProvider.overrideWithValue(catalog),
        bundledFiltersProvider.overrideWithValue(bundled),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    setUp(() => catalog = FakeFilterRepository());

    test('chips: Hairstyles and Beards first, then the API categories (no duplicates by name)', () async {
      catalog.categoryList = [testCategory('c1', 'Fun'), testCategory('c9', 'hairstyles')];
      final cats = await container().read(cameraCategoriesProvider.future);
      expect(cats.map((c) => c.name), ['Hairstyles', 'Beards', 'Fun']);
    });

    test('"All" lists the 15 bundled filters first, then the API ones', () async {
      catalog.filterList = [testSummary('f1', 'Glasses')];
      final list = await container().read(cameraFilterListProvider.future);
      expect(list, hasLength(16));
      expect(list.take(10).map((f) => f.categoryName).toSet(), {'Hairstyles'});
      expect(list.skip(10).take(5).map((f) => f.categoryName).toSet(), {'Beards'});
      expect(list.last.id, 'f1');
      expect(list.take(15).every((f) => f.thumbnailAsset != null), isTrue);
    });

    test('a bundled chip lists only its own filters (plus API filters of a same-named category)', () async {
      final api = FilterSummaryFactory.named('f7', 'Fade', 'Hairstyles');
      catalog.filterList = [api, testSummary('f1', 'Glasses')];
      final c = container();
      c.read(selectedCategoryProvider.notifier).select(bundledHairstylesCategoryId);
      final hairList = await c.read(cameraFilterListProvider.future);
      expect(hairList, hasLength(11));
      expect(hairList.map((f) => f.categoryName).toSet(), {'Hairstyles'});
      expect(hairList.last.id, 'f7');

      c.read(selectedCategoryProvider.notifier).select(bundledBeardsCategoryId);
      final beardList = await c.read(cameraFilterListProvider.future);
      expect(beardList.map((f) => f.name), ['Light Stubble', 'Short Boxed Beard', 'Full Beard', 'Goatee', 'Mustache']);
    });

    test('an API chip lists API filters only', () async {
      catalog.filterList = [testSummary('f1', 'Glasses', category: 'c1'), testSummary('f2', 'Hat', category: 'c2')];
      final c = container();
      c.read(selectedCategoryProvider.notifier).select('c2');
      expect((await c.read(cameraFilterListProvider.future)).map((f) => f.id), ['f2']);
    });

    test('offline: the bundled filters and chips still show when the API fails', () async {
      catalog
        ..categoriesError = const AppException.network()
        ..filtersError = const AppException.network();
      final c = container();
      expect((await c.read(cameraCategoriesProvider.future)).map((x) => x.name), ['Hairstyles', 'Beards']);
      expect(await c.read(cameraFilterListProvider.future), hasLength(15));
      c.read(selectedCategoryProvider.notifier).select(bundledBeardsCategoryId);
      expect(await c.read(cameraFilterListProvider.future), hasLength(5));
    });

    test('with nothing bundled an API failure is still an error (nothing to fall back on)', () async {
      catalog.filtersError = const AppException.network();
      final c = container(bundled: const []);
      c.listen(cameraFilterListProvider, (_, _) {});
      await expectLater(c.read(cameraFilterListProvider.future), throwsA(isA<AppException>()));
    });
  });

  group('the overlay engine with the bundled pictures', () {
    late Directory dir;
    late String photo;

    // An 800x1000 photo with a face box at (150, 350, 500x650): half the template's size.
    const box = Rect.fromLTWH(150, 350, 500, 650);
    Offset at(double fx, double fy) => Offset(400 + fx * 0.5, 350 + fy * 0.5);
    final frame = FaceFrame(
      faces: [
        TrackedFace(
          boundingBox: box,
          points: {
            FacePoint.leftEye: at(175, 520),
            FacePoint.rightEye: at(-175, 520),
            FacePoint.noseBase: at(0, 845),
            FacePoint.leftMouth: at(135, 1014),
            FacePoint.rightMouth: at(-135, 1014),
          },
        ),
      ],
      imageSize: const Size(800, 1000),
      mirrored: false,
    );

    setUp(() {
      dir = Directory.systemTemp.createTempSync('bundled_filters_engine_test');
      photo = '${dir.path}/photo.jpg';
      File(photo).writeAsBytesSync(
        img.encodeJpg(img.Image(width: 800, height: 1000)..clear(img.ColorRgba8(0, 200, 0, 255)), quality: 100),
      );
    });

    tearDown(() => dir.deleteSync(recursive: true));

    bool isPhotoGreen(img.Pixel p) => p.g > 170 && p.r < 70 && p.b < 70;

    int changedIn(img.Image out, Rect faceRegion) {
      final a = at(faceRegion.left, faceRegion.top);
      final b = at(faceRegion.right, faceRegion.bottom);
      var changed = 0;
      for (var y = a.dy.round().clamp(0, out.height); y < b.dy.round().clamp(0, out.height); y++) {
        for (var x = a.dx.round().clamp(0, out.width); x < b.dx.round().clamp(0, out.width); x++) {
          if (!isPhotoGreen(out.getPixel(x, y))) changed++;
        }
      }
      return changed;
    }

    for (final f in bundledFilters) {
      testWidgets('${f.name}: loads from the app bundle and is drawn onto the photo', (tester) async {
        await tester.runAsync(() async {
          final engine = OverlayArEngine(normalize: (path, {required mirror}) async => path);
          await engine.applyFilter(f.toArFilter(), assetPath: 'asset:${f.assetPath}');
          engine.onFaces(frame);
          final out = await engine.composeCapture(photo);
          expect(out, isNot(photo), reason: 'a filtered photo is a new file');

          final decoded = img.decodeJpg(File(out).readAsBytesSync())!;
          final region = f.isBeard ? const Rect.fromLTRB(-400, 900, 400, 1400) : const Rect.fromLTRB(-300, -250, 300, 0);
          expect(changedIn(decoded, region), greaterThan(300), reason: '${f.name} must be visible');
          expect(changedIn(decoded, const Rect.fromLTRB(-290, 380, 290, 560)), 0, reason: 'eyes and brows stay clear');
          await engine.dispose();
        });
      });
    }

    testWidgets('a missing bundled picture is reported, and the filter before it stays', (tester) async {
      await tester.runAsync(() async {
        final engine = OverlayArEngine(normalize: (path, {required mirror}) async => path);
        await engine.applyFilter(bundledFilters.first.toArFilter(), assetPath: 'asset:${bundledFilters.first.assetPath}');
        await expectLater(
          engine.applyFilter(bundledFilters[1].toArFilter(), assetPath: 'asset:assets/filters/hairstyles/nope.webp'),
          throwsA(anything),
        );
        engine.onFaces(frame);
        expect(await engine.composeCapture(photo), isNot(photo));
        await engine.dispose();
      });
    });

    testWidgets('switching replaces the previous picture, and resetting removes it', (tester) async {
      await tester.runAsync(() async {
        final engine = OverlayArEngine(normalize: (path, {required mirror}) async => path);
        final mustache = bundledFilters.firstWhere((f) => f.slug == 'mustache');
        final hairstyle = bundledFilters.first;
        await engine.applyFilter(mustache.toArFilter(), assetPath: 'asset:${mustache.assetPath}');
        await engine.applyFilter(hairstyle.toArFilter(), assetPath: 'asset:${hairstyle.assetPath}');
        engine.onFaces(frame);
        final out = img.decodeJpg(File(await engine.composeCapture(photo)).readAsBytesSync())!;
        expect(changedIn(out, const Rect.fromLTRB(-300, 920, 300, 1060)), 0, reason: 'the moustache is gone');
        expect(changedIn(out, const Rect.fromLTRB(-300, -250, 300, 0)), greaterThan(300), reason: 'the hair is on');

        await engine.applyFilter(null);
        await expectLater(engine.composeCapture(photo), throwsA(isA<ArEngineUnavailable>()));
        await engine.dispose();
      });
    });

    testWidgets('with no face the photo is handed back unchanged', (tester) async {
      await tester.runAsync(() async {
        final engine = OverlayArEngine(normalize: (path, {required mirror}) async => path);
        await engine.applyFilter(bundledFilters.first.toArFilter(), assetPath: 'asset:${bundledFilters.first.assetPath}');
        engine.onFaces(const FaceFrame(faces: [], imageSize: Size(800, 1000), mirrored: false));
        expect(await engine.composeCapture(photo), photo);
        await engine.dispose();
      });
    });
  });
}

/// Small helper: a summary with a given category name.
class FilterSummaryFactory {
  static FilterSummary named(String id, String name, String categoryName) => testSummaryIn(id, name, categoryName);
}
