import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';
import 'package:snap_filter_app/features/filters/data/bundled_filters.dart';

import '../support/fakes.dart';
import 'camera_fakes.dart';

/// The 15 bundled hairstyle / beard filters in the camera's filter browser: listing, selecting,
/// switching, resetting, offline use.
void main() {
  late FakeCameraService camera;
  late FakeFaceTracker tracker;
  late FakeRenderingEngine engine;
  late CameraTestRig rig;

  Future<void> pumpScreen(WidgetTester tester) async {
    rig = CameraTestRig(camera: camera, tracker: tracker, engine: engine, bundled: bundledFilters);
    // Wide enough that the lazily built strip shows every tile at once.
    tester.view.physicalSize = const Size(6000, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(testConfig), ...rig.overrides],
      child: const MaterialApp(home: CameraScreen()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
  }

  setUp(() {
    camera = FakeCameraService();
    tracker = FakeFaceTracker();
    engine = FakeRenderingEngine();
  });

  Finder tile(BundledFilter f) => find.byKey(Key('filter-${f.id}'));

  testWidgets('all 15 filters are listed with a name and a bundled thumbnail', (tester) async {
    await pumpScreen(tester);
    for (final f in bundledFilters) {
      expect(tile(f), findsOneWidget, reason: f.name);
      expect(find.descendant(of: tile(f), matching: find.text(f.name)), findsOneWidget);
      final image = tester.widget<Image>(find.descendant(of: tile(f), matching: find.byType(Image)));
      expect(image.image, isA<ResizeImage>(), reason: 'decoded at thumbnail size');
      expect((image.image as ResizeImage).imageProvider, isA<AssetImage>());
      expect(((image.image as ResizeImage).imageProvider as AssetImage).assetName, f.thumbnailAssetPath);
    }
    expect(find.byKey(const Key('filter-none')), findsOneWidget);
  });

  testWidgets('there are Hairstyles and Beards categories next to All; each shows only its own filters',
      (tester) async {
    await pumpScreen(tester);
    expect(find.byKey(const Key('category-all')), findsOneWidget);
    expect(find.byKey(const Key('category-$bundledHairstylesCategoryId')), findsOneWidget);
    expect(find.byKey(const Key('category-$bundledBeardsCategoryId')), findsOneWidget);

    await tester.tap(find.byKey(const Key('category-$bundledBeardsCategoryId')));
    await tester.pumpAndSettle();
    for (final f in bundledFilters) {
      expect(tile(f), f.isBeard ? findsOneWidget : findsNothing, reason: f.name);
    }

    await tester.tap(find.byKey(const Key('category-$bundledHairstylesCategoryId')));
    await tester.pumpAndSettle();
    for (final f in bundledFilters) {
      expect(tile(f), f.isBeard ? findsNothing : findsOneWidget, reason: f.name);
    }

    await tester.tap(find.byKey(const Key('category-all')));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('filter-bundled-')),
        findsNWidgets(15));
  });

  testWidgets('every filter applies as soon as it is tapped, straight from the app (no download)', (tester) async {
    await pumpScreen(tester);
    for (final f in bundledFilters) {
      await tester.tap(tile(f));
      await tester.pumpAndSettle();
      final (applied, path) = engine.applied.last;
      expect(applied?.id, f.id, reason: f.name);
      expect(applied?.categoryName, f.categoryName);
      expect(applied?.fit, f.fit);
      expect(path, 'asset:${f.assetPath}');
    }
    expect(engine.applied, hasLength(15));
    expect(rig.loader.requested, isEmpty, reason: 'bundled filters never use the API loader');
    expect(rig.catalog.invalidations, 0);
  });

  testWidgets('the selected filter is marked; switching moves the mark and keeps the camera running',
      (tester) async {
    await pumpScreen(tester);
    final first = bundledFilters[4]; // Pompadour
    final second = bundledFilters[13]; // Goatee
    await tester.tap(tile(first));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(tile(first)).flagsCollection.isSelected, Tristate.isTrue);

    await tester.tap(tile(second));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(tile(second)).flagsCollection.isSelected, Tristate.isTrue);
    expect(tester.getSemantics(tile(first)).flagsCollection.isSelected, isNot(Tristate.isTrue));
    expect(engine.applied.map((a) => a.$1?.id), [first.id, second.id]);
    expect(camera.openedFacings, hasLength(1), reason: 'switching must not restart the camera');

    final container = ProviderScope.containerOf(tester.element(find.byType(CameraScreen)));
    expect(container.read(cameraControllerProvider).activeFilter?.id, second.id);
  });

  testWidgets('the "none" tile removes the filter; the previous overlay is gone', (tester) async {
    await pumpScreen(tester);
    await tester.tap(tile(bundledFilters.first));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(CameraScreen)));
    expect(container.read(cameraControllerProvider).activeFilter, isNotNull);

    await tester.tap(find.byKey(const Key('filter-none')));
    await tester.pumpAndSettle();
    expect(container.read(cameraControllerProvider).activeFilter, isNull);
    expect(engine.applied.last, (null, null), reason: 'the engine was told to clear the overlay');

    // And a new one can be applied after a reset.
    await tester.tap(tile(bundledFilters.last));
    await tester.pumpAndSettle();
    expect(container.read(cameraControllerProvider).activeFilter?.id, bundledFilters.last.id);
  });

  testWidgets('works offline: the API failing does not hide the 15 filters', (tester) async {
    rig = CameraTestRig(camera: camera, tracker: tracker, engine: engine, bundled: bundledFilters);
    rig.catalog
      ..categoriesError = const AppException.network()
      ..filtersError = const AppException.network();
    tester.view.physicalSize = const Size(6000, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(testConfig), ...rig.overrides],
      child: const MaterialApp(home: CameraScreen()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('filters-retry')), findsNothing);
    for (final f in bundledFilters) {
      expect(tile(f), findsOneWidget, reason: f.name);
    }
    await tester.tap(tile(bundledFilters[2]));
    await tester.pumpAndSettle();
    expect(engine.applied.last.$1?.id, bundledFilters[2].id);
  });

  testWidgets('API filters still sit after the bundled ones and download as before', (tester) async {
    rig = CameraTestRig(camera: camera, tracker: tracker, engine: engine, bundled: bundledFilters);
    rig.catalog.filterList = [testSummary('f1', 'Glasses')];
    tester.view.physicalSize = const Size(6000, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(testConfig), ...rig.overrides],
      child: const MaterialApp(home: CameraScreen()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('filter-f1')));
    await tester.pumpAndSettle();
    expect(rig.loader.requested, ['f1']);
    expect(engine.applied.last.$2, '/cache/f1.asset');
    expect(engine.applied.last.$1, isA<ArFilter>().having((f) => f.fit, 'fit', isNull));
  });
}
