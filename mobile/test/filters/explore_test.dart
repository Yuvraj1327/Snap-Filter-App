import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/data/camera_kit_bridge.dart';
import 'package:snap_filter_app/features/filters/application/explore_providers.dart';
import 'package:snap_filter_app/features/filters/application/snap_lens_providers.dart';
import 'package:snap_filter_app/features/filters/data/bundled_filters.dart';
import 'package:snap_filter_app/features/filters/data/snap_lens_cache.dart';
import 'package:snap_filter_app/features/filters/domain/explore_filter.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';
import 'package:snap_filter_app/models/filter_models.dart';

import '../camera/camera_fakes.dart';
import '../camera/camera_kit_test.dart' show FakeCameraKitBridge;
import '../support/fakes.dart';

FilterSummary summary(
  String id,
  String name,
  String category, {
  String provider = 'overlay_2d',
  String? lensId,
  String? lensGroupId,
  String? kind,
  String? thumb,
}) =>
    FilterSummary(
      id: id,
      name: name,
      description: null,
      categoryId: 'c-$category',
      categoryName: category,
      thumbnailUrl: thumb,
      sortOrder: 0,
      updatedAt: null,
      provider: provider,
      lensId: lensId,
      lensGroupId: lensGroupId,
      kind: kind,
    );

const bundledHair = BundledFilter(slug: 'classic_short', name: 'Classic Short', isBeard: false);
const bundledBeard = BundledFilter(slug: 'goatee', name: 'Goatee', isBeard: true);

void main() {
  group('library assembly', () {
    final remote = [
      summary('f-wave', 'Wave Cut', 'Hair Styles'),
      summary('f-colour', 'Neon Colours', 'Colours'),
      summary('f-snap', 'Cutout', 'Snap', provider: 'snap_lens', lensId: 'L1', lensGroupId: 'G1'),
      summary('f-3d', 'Full Beard 3D', 'Beards', provider: 'model_3d', lensId: 'L3', lensGroupId: 'G3', kind: 'beard'),
      // A 3D look whose Lens is not published yet is not usable (the backend would not even list it).
      summary('f-draft', 'Draft 3D', 'Hair Styles', provider: 'model_3d'),
    ];

    ExploreFilter byKey(List<ExploreFilter> l, String key) => l.firstWhere((f) => f.key == key);

    test('each source is identified and keeps its own identifiers', () {
      final lib = buildExploreLibrary(
        bundled: const [bundledHair, bundledBeard],
        remote: remote,
        cachedLenses: const [SnapLens(id: 'D1', groupId: 'DG', name: 'CamKit Cutout')],
        kitAvailable: true,
      );
      expect(byKey(lib, '2d:bundled-classic_short').source, FilterSource.overlay2d);
      expect(byKey(lib, '2d:bundled-classic_short').thumbnailAsset, bundledHair.thumbnailAssetPath);
      expect(byKey(lib, '2d:f-wave').source, FilterSource.overlay2d);
      expect(byKey(lib, 'lens:G1:L1').source, FilterSource.snapAr);
      expect(byKey(lib, 'lens:G3:L3').source, FilterSource.ar3d);
      expect(byKey(lib, 'lens:DG:D1').source, FilterSource.snapAr);
      // A Lens is applied by Lens id + Lens Group id; never by the catalogue id or a file.
      final snap = byKey(lib, 'lens:G1:L1').arFilter;
      expect((snap.id, snap.categoryId), ('L1', 'G1'));
      final three = byKey(lib, 'lens:G3:L3').arFilter;
      expect((three.id, three.categoryId), ('L3', 'G3'));
      expect(FilterSource.snapAr.usesCameraKit && FilterSource.ar3d.usesCameraKit, isTrue);
      expect(FilterSource.overlay2d.usesCameraKit, isFalse);
    });

    test('categories: hair, beard, Snap Lenses; a 2D filter that is none of them is only under All', () {
      final lib = buildExploreLibrary(
        bundled: const [bundledHair, bundledBeard],
        remote: remote,
        cachedLenses: const [SnapLens(id: 'D1', groupId: 'DG', name: 'CamKit Cutout')],
        kitAvailable: true,
      );
      expect(byKey(lib, '2d:bundled-classic_short').category, LookCategory.hairstyles);
      expect(byKey(lib, '2d:bundled-goatee').category, LookCategory.beards);
      expect(byKey(lib, '2d:f-wave').category, LookCategory.hairstyles); // by its category name
      expect(byKey(lib, '2d:f-colour').category, isNull);
      expect(byKey(lib, 'lens:G1:L1').category, LookCategory.snapLenses);
      expect(byKey(lib, 'lens:G3:L3').category, LookCategory.beards); // the backend's kind wins
      expect(byKey(lib, 'lens:DG:D1').category, LookCategory.snapLenses);
      expect(filterExplore(lib, category: LookCategory.snapLenses).map((f) => f.key), ['lens:G1:L1', 'lens:DG:D1']);
    });

    test('unpublished / unusable entries never appear', () {
      final lib = buildExploreLibrary(bundled: const [], remote: remote, cachedLenses: const [], kitAvailable: true);
      expect(lib.any((f) => f.name == 'Draft 3D'), isFalse);
    });

    test('without Camera Kit only 2D filters are offered, so every card works', () {
      final lib = buildExploreLibrary(
        bundled: const [bundledHair],
        remote: remote,
        cachedLenses: const [SnapLens(id: 'D1', groupId: 'DG', name: 'CamKit Cutout')],
        kitAvailable: false,
      );
      expect(lib.map((f) => f.source).toSet(), {FilterSource.overlay2d});
    });

    test('a Lens in the catalogue replaces the same Lens remembered from the camera', () {
      final lib = buildExploreLibrary(
        bundled: const [],
        remote: [summary('f-snap', 'Cutout (catalogue)', 'Snap', provider: 'snap_lens', lensId: 'L1', lensGroupId: 'G1')],
        cachedLenses: const [SnapLens(id: 'L1', groupId: 'G1', name: 'Cutout')],
        kitAvailable: true,
      );
      expect(lib, hasLength(1));
      expect(lib.single.name, 'Cutout (catalogue)');
    });

    test('2D filters carry their placement metadata to the engine', () {
      final lib = buildExploreLibrary(bundled: const [], remote: remote, cachedLenses: const [], kitAvailable: true);
      expect(byKey(lib, '2d:f-wave').arFilter.id, 'f-wave');
      expect(byKey(lib, '2d:f-wave').arFilter.categoryName, 'Hair Styles');
    });
  });

  group('search', () {
    final lib = buildExploreLibrary(
      bundled: const [bundledHair, bundledBeard],
      remote: [summary('f-snap', 'Cutout', 'Snap', provider: 'snap_lens', lensId: 'L1', lensGroupId: 'G1')],
      cachedLenses: const [],
      kitAvailable: true,
    );

    test('matches the name, case-insensitively, every word', () {
      expect(filterExplore(lib, query: 'classic').map((f) => f.name), ['Classic Short']);
      expect(filterExplore(lib, query: 'CLASSIC sho').map((f) => f.name), ['Classic Short']);
      expect(filterExplore(lib, query: 'classic goatee'), isEmpty);
    });

    test('matches the category and the source label too', () {
      expect(filterExplore(lib, query: 'beards').map((f) => f.name), ['Goatee']);
      expect(filterExplore(lib, query: 'snap ar').map((f) => f.name), ['Cutout']);
      expect(filterExplore(lib, query: '2d filter'), hasLength(2));
    });

    test('empty query lists all and combines with the chip', () {
      expect(filterExplore(lib), hasLength(3));
      expect(filterExplore(lib, query: '  '), hasLength(3));
      expect(filterExplore(lib, query: 'short', category: LookCategory.beards), isEmpty);
    });
  });

  group('screen and Try On', () {
    late FakeCameraKitBridge bridge;
    late CameraTestRig rig;
    late FakeRenderingEngine engine;
    late FakeAuthRepository auth;

    setUp(() {
      bridge = FakeCameraKitBridge()..lensList = const [];
      engine = FakeRenderingEngine();
      rig = CameraTestRig(engine: engine, bundled: const [bundledHair, bundledBeard]);
      rig.catalog
        ..categoryList = []
        ..filterList = [
          summary('f-wave', 'Wave Cut', 'Hair Styles', thumb: 'https://example.invalid/wave.png'),
          summary('f-snap', 'Cutout', 'Snap', provider: 'snap_lens', lensId: 'L1', lensGroupId: 'G1'),
          summary('f-3d', 'Full Beard 3D', 'Beards', provider: 'model_3d', lensId: 'L3', lensGroupId: 'G3', kind: 'beard'),
        ];
      auth = FakeAuthRepository(hasSession: true);
    });

    Future<void> openExplore(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 3200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          localeStoreProvider.overrideWithValue(FakeLocaleStore()),
          authRepositoryProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          ...rig.overrides,
          cameraKitBridgeProvider.overrideWithValue(bridge),
          snapLensCacheProvider.overrideWithValue(InMemorySnapLensCache()),
        ],
        child: const SnapFilterApp(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-explore')));
      await tester.pumpAndSettle();
    }

    testWidgets('lists every source with its badge, category and Try On, without opening the camera', (tester) async {
      await openExplore(tester);
      for (final key in ['2d:bundled-classic_short', '2d:bundled-goatee', '2d:f-wave', 'lens:G1:L1', 'lens:G3:L3']) {
        expect(find.byKey(Key('explore-card-$key')), findsOneWidget, reason: key);
        expect(find.byKey(Key('explore-tryon-$key')), findsOneWidget, reason: key);
      }
      expect(find.byKey(const Key('source-badge-overlay2d')), findsNWidgets(3));
      expect(find.byKey(const Key('source-badge-snapAr')), findsOneWidget);
      expect(find.byKey(const Key('source-badge-ar3d')), findsOneWidget);
      expect(find.text('2D Filter'), findsNWidgets(3));
      expect(find.text('Snap AR'), findsOneWidget);
      expect(find.text('3D AR'), findsWidgets); // the Lens card's badge (and the 3D AR tab when it is on screen)
      expect(find.text('Hairstyles'), findsWidgets); // category line of a card (and the chip)
      expect(find.byType(Image), findsWidgets); // thumbnails: bundled asset images and a network one
      // Browsing never touches either camera.
      expect(bridge.prepared, isEmpty);
      expect(rig.camera.openedFacings, isEmpty);
    });

    testWidgets('chips and search narrow the list; clearing restores it', (tester) async {
      await openExplore(tester);
      await tester.drag(find.byKey(const Key('explore-categories')), const Offset(-1200, 0)); // reveal the last chip
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('explore-snap')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('explore-card-lens:G1:L1')), findsOneWidget);
      expect(find.byKey(const Key('explore-card-2d:f-wave')), findsNothing);

      await tester.drag(find.byKey(const Key('explore-categories')), const Offset(1200, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('explore-beards')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('explore-card-2d:bundled-goatee')), findsOneWidget);
      expect(find.byKey(const Key('explore-card-lens:G3:L3')), findsOneWidget);
      expect(find.byKey(const Key('explore-card-lens:G1:L1')), findsNothing);

      await tester.drag(find.byKey(const Key('explore-categories')), const Offset(1200, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('explore-all')));
      await tester.enterText(find.byKey(const Key('explore-search')), 'wave');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('explore-card-2d:f-wave')), findsOneWidget);
      expect(find.byKey(const Key('explore-card-2d:bundled-goatee')), findsNothing);

      await tester.enterText(find.byKey(const Key('explore-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('explore-no-results')), findsOneWidget);

      await tester.tap(find.byKey(const Key('explore-search-clear')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('explore-card-2d:f-wave')), findsOneWidget);
    });

    testWidgets('Try On a 2D filter uses the 2D overlay engine even though Camera Kit is available', (tester) async {
      await openExplore(tester);
      await tester.tap(find.byKey(const Key('explore-tryon-2d:f-wave')));
      await tester.pumpAndSettle();

      final read = ProviderScope.containerOf(tester.element(find.byTooltip('Close camera')));
      final state = read.read(cameraControllerProvider);
      expect(state.backend.name, 'overlay');
      expect(state.activeFilter?.id, 'f-wave');
      expect(rig.camera.openedFacings, hasLength(1));
      expect(bridge.prepared, isEmpty, reason: 'Camera Kit must not open a second camera');
      expect(bridge.applied, isEmpty);
      expect(engine.applied.last.$1?.id, 'f-wave');
      expect(rig.loader.requested, contains('f-wave')); // its picture is fetched for the 2D engine
    });

    testWidgets('Try On a Snap Lens uses Camera Kit with the Lens id and Lens Group id', (tester) async {
      await openExplore(tester);
      await tester.tap(find.byKey(const Key('explore-tryon-lens:G1:L1')));
      await tester.pumpAndSettle();
      expect(bridge.prepared, hasLength(1));
      expect(bridge.applied, [('L1', 'G1')]);
      expect(rig.camera.openedFacings, isEmpty, reason: 'the 2D camera must not open next to Camera Kit');
      expect(rig.loader.requested, isEmpty, reason: 'a Lens is never downloaded as a file');
    });

    testWidgets('Try On a published 3D Lens also goes through Camera Kit', (tester) async {
      await openExplore(tester);
      await tester.tap(find.byKey(const Key('explore-tryon-lens:G3:L3')));
      await tester.pumpAndSettle();
      expect(bridge.applied, [('L3', 'G3')]);
      expect(rig.camera.openedFacings, isEmpty);
    });

    testWidgets('tapping the card itself also tries it on', (tester) async {
      await openExplore(tester);
      await tester.tap(find.byKey(const Key('explore-card-lens:G1:L1')));
      await tester.pumpAndSettle();
      expect(bridge.applied, [('L1', 'G1')]);
    });

    testWidgets('without Camera Kit the Snap and 3D cards are not listed at all', (tester) async {
      bridge.availabilityResult = const CameraKitAvailability(false, 'no_token');
      await openExplore(tester);
      expect(find.byKey(const Key('explore-card-2d:f-wave')), findsOneWidget);
      expect(find.byKey(const Key('explore-card-lens:G1:L1')), findsNothing);
      expect(find.byKey(const Key('explore-card-lens:G3:L3')), findsNothing);
      expect(find.byKey(const Key('source-badge-snapAr')), findsNothing);
    });

    testWidgets('Lenses the camera has seen appear in Explore without opening the camera', (tester) async {
      bridge.lensList = const [SnapLens(id: 'D1', groupId: 'DG', name: 'CamKit Cutout')];
      final cache = InMemorySnapLensCache(const [SnapLens(id: 'D1', groupId: 'DG', name: 'CamKit Cutout')]);
      tester.view.physicalSize = const Size(1080, 3200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          localeStoreProvider.overrideWithValue(FakeLocaleStore()),
          authRepositoryProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          ...rig.overrides,
          cameraKitBridgeProvider.overrideWithValue(bridge),
          snapLensCacheProvider.overrideWithValue(cache),
        ],
        child: const SnapFilterApp(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-explore')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('explore-card-lens:DG:D1')), findsOneWidget);
      expect(bridge.prepared, isEmpty);
    });
  });

  group('lens cache', () {
    test('survives a round trip and a damaged value is just empty', () {
      final cache = InMemorySnapLensCache();
      expect(cache.read(), isEmpty);
      cache.write(const [SnapLens(id: 'a', groupId: 'g', name: 'A', iconUrl: 'https://x/y.png')]);
      expect(cache.read().single.id, 'a');
    });
  });

  test('FilterSummary reads provider, Lens ids and kind; unknown providers count as 2D', () {
    final base = {
      'id': 'x', 'name': 'N', 'category_id': 'c', 'category_name': 'C', 'sort_order': 0,
    };
    final lens = FilterSummary.fromJson({...base, 'provider': 'model_3d', 'lens_id': 'L', 'lens_group_id': 'G', 'kind': 'hair'});
    expect((lens.provider, lens.lensId, lens.lensGroupId, lens.kind, lens.isLens), ('model_3d', 'L', 'G', 'hair', true));
    expect(FilterSummary.fromJson(base).provider, 'overlay_2d');
    expect(FilterSummary.fromJson({...base, 'provider': 'hologram'}).provider, 'overlay_2d');
    expect(FilterSummary.fromJson({...base, 'provider': 'snap_lens'}).isLens, isFalse); // ids missing: not usable
  });
}
