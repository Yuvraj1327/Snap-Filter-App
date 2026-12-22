import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/data/camera_kit_bridge.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/application/custom_ar_providers.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_bundled.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_camera_service.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/filters/application/preview_image_providers.dart';
import 'package:snap_filter_app/features/filters/application/snap_lens_providers.dart';
import 'package:snap_filter_app/features/filters/data/preview_image_store.dart';
import 'package:snap_filter_app/features/filters/data/snap_lens_cache.dart';
import 'package:snap_filter_app/features/filters/presentation/filter_preview_image.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';

import '../camera/camera_fakes.dart';
import '../camera/camera_kit_test.dart' show FakeCameraKitBridge;
import '../custom_ar/face_tracking/fake_tracking_repository.dart';
import '../custom_ar/prototype/custom_ar_prototype_test.dart' show realProfiles;
import '../custom_ar/renderer/fake_ar_renderer_repository.dart';
import '../support/fakes.dart';
import 'explore_test.dart' show bundledBeard, bundledHair;

/// The Explore tab as a 3D AR catalogue with realistic human previews, and Try On going to the camera with the exact model.
void main() {
  late FakeFaceTrackingRepository tracking;
  late FakeArRendererRepository renderer;
  late CameraTestRig rig;
  late InMemoryPreviewImageStore previews;

  final bundled = bundledSpecsFromFitJson((jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>());
  const ids = ['classic_short', 'textured_crop', 'side_part', 'modern_quiff', 'curly_top', 'pompadour', 'undercut', 'slick_back', 'wavy_medium', 'long_layered', 'light_stubble', 'short_boxed_beard', 'full_beard', 'goatee', 'mustache'];

  setUp(() {
    tracking = FakeFaceTrackingRepository();
    renderer = FakeArRendererRepository();
    previews = InMemoryPreviewImageStore();
    rig = CameraTestRig(bundled: const [bundledHair, bundledBeard]);
    rig.catalog.categoryList = [];
    rig.catalog.filterList = [];
  });

  Future<void> openExplore(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final engine = CustomArEngine(
      renderer: renderer,
      loadProfiles: () async => realProfiles(),
      loadLibrary: () async => CustomArLibrary.merge(bundled: bundled, remote: const []),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(testConfig),
        localeStoreProvider.overrideWithValue(FakeLocaleStore()),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository(hasSession: true)),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        ...rig.overrides,
        cameraKitBridgeProvider.overrideWithValue(FakeCameraKitBridge()..availabilityResult = const CameraKitAvailability(false, 'no_token')),
        snapLensCacheProvider.overrideWithValue(InMemorySnapLensCache()),
        customArCameraServiceProvider.overrideWithValue(CustomArCameraService(tracking: tracking, renderer: renderer)),
        customArEngineProvider.overrideWithValue(engine),
        customArBundledProvider.overrideWith((ref) async => bundled),
        customArRemoteProvider.overrideWith((ref) async => const []),
        previewImageStoreProvider.overrideWithValue(previews),
      ],
      child: const SnapFilterApp(),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav-explore')));
    await tester.pumpAndSettle();
  }

  /// Taps a category chip, scrolling the chip row sideways until it is on screen.
  Future<void> chip(WidgetTester tester, String key) async {
    final row = find.byKey(const Key('explore-categories'));
    for (var i = 0; i < 6 && find.byKey(Key(key)).hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(row, const Offset(-300, 0));
      await tester.pumpAndSettle();
      if (find.byKey(Key(key)).hitTestable().evaluate().isNotEmpty) break;
    }
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, String key) async {
    await tester.scrollUntilVisible(
      find.byKey(Key(key)),
      300,
      scrollable: find.descendant(of: find.byKey(const Key('explore-grid')), matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('the 3D AR tab lists all fifteen looks, each card with its own human preview, name, category, 3D AR badge and Try On', (tester) async {
    await openExplore(tester);
    await chip(tester, 'explore-3d');
    for (final id in ids) {
      await reveal(tester, 'explore-card-3d:$id');
      final card = find.byKey(Key('explore-card-3d:$id'));
      final preview = tester.widget<FilterPreviewImage>(find.descendant(of: card, matching: find.byType(FilterPreviewImage)));
      expect(preview.asset, 'assets/models/previews/$id.webp', reason: 'the preview of $id');
      expect(find.descendant(of: card, matching: find.byKey(const Key('source-badge-custom3d'))), findsOneWidget, reason: id);
      expect(find.byKey(Key('explore-tryon-3d:$id')), findsOneWidget, reason: id);
      final spec = bundled.firstWhere((s) => s.modelId == id);
      expect(tester.widget<Text>(find.byKey(Key('explore-name-3d:$id'))).data, spec.name, reason: id);
      expect(tester.widget<Text>(find.byKey(Key('explore-meta-3d:$id'))).data, '${spec.categoryName} · 3D model', reason: id);
    }
    expect(find.byKey(const Key('explore-card-2d:bundled-classic_short')), findsNothing, reason: 'the 2D legacy look is not in the 3D tab');
  });

  testWidgets('categories: Hairstyles / Beards / Legacy 2D / All narrow the catalogue', (tester) async {
    await openExplore(tester);
    expect(find.byKey(const Key('explore-card-3d:classic_short')), findsOneWidget);
    await chip(tester, 'explore-beards');
    expect(find.byKey(const Key('explore-card-3d:full_beard')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-3d:classic_short')), findsNothing);
    expect(find.byKey(const Key('explore-card-2d:bundled-goatee')), findsOneWidget);
    await chip(tester, 'explore-hairstyles');
    expect(find.byKey(const Key('explore-card-3d:classic_short')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-3d:full_beard')), findsNothing);
    await chip(tester, 'explore-legacy2d');
    expect(find.byKey(const Key('explore-card-2d:bundled-classic_short')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-3d:classic_short')), findsNothing);
  });

  testWidgets('search finds a 3D look by name or category, and says so when there is none', (tester) async {
    await openExplore(tester);
    await chip(tester, 'explore-3d');
    await tester.enterText(find.byKey(const Key('explore-search')), 'mustache');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-card-3d:mustache')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-3d:goatee')), findsNothing);
    await tester.enterText(find.byKey(const Key('explore-search')), 'curly');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-card-3d:curly_top')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('explore-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-no-results')), findsOneWidget);
  });

  testWidgets('Try On opens the camera once, applies exactly that 3D model through the custom engine, and photos still work', (tester) async {
    await openExplore(tester);
    await chip(tester, 'explore-3d');
    await reveal(tester, 'explore-tryon-3d:full_beard');
    final shownPreview = tester.widget<FilterPreviewImage>(
      find.descendant(of: find.byKey(const Key('explore-card-3d:full_beard')), matching: find.byType(FilterPreviewImage)),
    );
    await tester.tap(find.byKey(const Key('explore-tryon-3d:full_beard')));
    await tester.pumpAndSettle();
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 50));

    final container = ProviderScope.containerOf(tester.element(find.byTooltip('Close camera')));
    final state = container.read(cameraControllerProvider);
    expect(state.backend, CameraBackend.custom3d);
    expect(state.customActiveIds, {'custom3d:full_beard'});
    expect(renderer.fitted.map((f) => f.id), ['full_beard'], reason: 'only the model of the card that was tapped');
    expect(renderer.fitted.single.assetPath, realProfiles()['full_beard']!.assetPath);
    expect(shownPreview.asset, 'assets/models/previews/full_beard.webp', reason: 'the picture that was on the card');
    expect(tracking.startCalls, hasLength(1), reason: 'the camera was opened once, not restarted to apply the filter');
    expect(rig.camera.liveCameras, 0, reason: 'no second camera next to the native tracking one');

    final outcome = await container.read(cameraControllerProvider.notifier).capture();
    expect(outcome!.isSaved, isTrue, reason: 'photo capture still works with the Try On filter');
    expect(rig.saver.saved, ['/tmp/composite.jpg']);
  });

  testWidgets('without the 3D engine (unsupported device) no 3D card is offered, so nothing is shown that cannot run', (tester) async {
    renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
    await openExplore(tester);
    expect(find.byKey(const Key('explore-card-3d:classic_short')), findsNothing);
    expect(find.byKey(const Key('explore-card-2d:bundled-classic_short')), findsOneWidget);
  });
}
