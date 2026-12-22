import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/application/custom_ar_providers.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_bundled.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_camera_service.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/features/filters/application/preview_image_providers.dart';
import 'package:snap_filter_app/features/filters/data/preview_image_store.dart';
import 'package:snap_filter_app/features/filters/presentation/filter_browser.dart';
import 'package:snap_filter_app/features/filters/presentation/filter_preview_image.dart';
import 'package:snap_filter_app/theme/app_spacing.dart';

import '../custom_ar/face_tracking/fake_tracking_repository.dart';
import '../custom_ar/prototype/custom_ar_prototype_test.dart' show realProfiles;
import '../custom_ar/renderer/fake_ar_renderer_repository.dart';
import '../support/fakes.dart';
import 'camera_fakes.dart';
import 'camera_kit_test.dart' show FakeCameraKitBridge;

/// The Snapchat-style 3D carousel of the camera: one circular human preview per filter, and the model that is applied is always the
/// one of the tapped preview. The native side is replaced by fakes (no physical device here).
void main() {
  late FakeCameraService camera;
  late FakeFaceTrackingRepository tracking;
  late FakeArRendererRepository renderer;
  late InMemoryPreviewImageStore previews;
  late ProviderContainer container;

  final bundled = bundledSpecsFromFitJson((jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>());

  Future<void> pumpScreen(WidgetTester tester, {List<CustomArFilterSpec> remote = const []}) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final rig = CameraTestRig(camera: camera, tracker: FakeFaceTracker(), engine: FakeRenderingEngine());
    final engine = CustomArEngine(
      renderer: renderer,
      loadProfiles: () async => realProfiles(),
      loadLibrary: () async => CustomArLibrary.merge(bundled: bundled, remote: remote),
    );
    final List<Override> overrides = [
      appConfigProvider.overrideWithValue(testConfig),
      ...rig.overrides,
      cameraKitBridgeProvider.overrideWithValue(FakeCameraKitBridge()),
      customArCameraServiceProvider.overrideWithValue(CustomArCameraService(tracking: tracking, renderer: renderer)),
      customArEngineProvider.overrideWithValue(engine),
      customArBundledProvider.overrideWith((ref) async => bundled),
      customArRemoteProvider.overrideWith((ref) async => remote),
      previewImageStoreProvider.overrideWithValue(previews),
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
      child: Consumer(builder: (context, ref, _) {
        container = ProviderScope.containerOf(context);
        return const MaterialApp(home: CameraScreen());
      }),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 20));
  }

  Finder strip() => find.byKey(const Key('custom-filter-strip'));

  /// Scrolls the carousel so that [id]'s tile is on screen (the list builds its tiles lazily).
  Future<void> reveal(WidgetTester tester, String id) async {
    final all = [...bundled, ...container.read(customArLibraryProvider).requireValue.all.where((s) => !bundled.contains(s))];
    final index = all.indexWhere((s) => s.modelId == id) + 1; // + the "no filter" tile
    final position = tester.state<ScrollableState>(find.descendant(of: strip(), matching: find.byType(Scrollable))).position;
    const extent = FilterBrowser.thumbSize + 8 + AppSpacing.sm;
    position.jumpTo((index * extent - position.viewportDimension / 2).clamp(0.0, position.maxScrollExtent));
    await tester.pump();
  }

  setUp(() {
    camera = FakeCameraService();
    tracking = FakeFaceTrackingRepository();
    renderer = FakeArRendererRepository();
    previews = InMemoryPreviewImageStore();
  });

  testWidgets('3D AR opens by default and every one of the fifteen filters shows its OWN human preview', (tester) async {
    await pumpScreen(tester);
    expect(strip(), findsOneWidget);
    for (final spec in bundled) {
      await reveal(tester, spec.modelId);
      final tile = find.byKey(Key('filter-custom3d:${spec.modelId}'));
      final preview = tester.widget<FilterPreviewImage>(find.descendant(of: tile, matching: find.byType(FilterPreviewImage)));
      expect(preview.asset, 'assets/models/previews/${spec.modelId}.webp', reason: spec.modelId);
      expect(find.descendant(of: tile, matching: find.text(spec.name)), findsOneWidget, reason: 'the name is under the thumbnail');
    }
  });

  testWidgets('tapping a preview applies the 3D model of that same filter (never another), without restarting the camera', (tester) async {
    await pumpScreen(tester);
    expect(tracking.startCalls, hasLength(1));
    for (final id in ['classic_short', 'textured_crop', 'side_part', 'modern_quiff', 'curly_top', 'pompadour', 'undercut', 'slick_back', 'wavy_medium', 'long_layered', 'light_stubble', 'short_boxed_beard', 'full_beard', 'goatee', 'mustache']) {
      await reveal(tester, id);
      await tester.tap(find.byKey(Key('filter-custom3d:$id')));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
      expect(renderer.fitted.last.id, id, reason: 'the model fitted after tapping "$id"');
      final profile = realProfiles()[id]!;
      expect(renderer.fitted.last.assetPath, profile.assetPath, reason: '$id uses its own GLB');
      expect(container.read(cameraControllerProvider).customActiveIds, contains('custom3d:$id'));
    }
    expect(tracking.startCalls, hasLength(1), reason: 'switching filters never reopens the camera');
    expect(tracking.stopCalls, 0);
  });

  testWidgets('a hairstyle and a beard are shown together; picking another hairstyle replaces only the hair', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byKey(const Key('filter-custom3d:classic_short')));
    await tester.pump(const Duration(milliseconds: 20));
    await reveal(tester, 'full_beard');
    await tester.tap(find.byKey(const Key('filter-custom3d:full_beard')));
    await tester.pump(const Duration(milliseconds: 20));
    await reveal(tester, 'side_part');
    await tester.tap(find.byKey(const Key('filter-custom3d:side_part')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(container.read(cameraControllerProvider).customActiveIds, {'custom3d:side_part', 'custom3d:full_beard'});
  });

  testWidgets('the Hairstyles / Beards chips filter the carousel', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byKey(const Key('custom-kind-beard')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('filter-custom3d:full_beard')), findsOneWidget);
    expect(find.byKey(const Key('filter-custom3d:classic_short')), findsNothing);
    await tester.tap(find.byKey(const Key('custom-kind-hair')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('filter-custom3d:classic_short')), findsOneWidget);
    expect(find.byKey(const Key('filter-custom3d:mustache')), findsNothing);
  });

  testWidgets('a look chosen elsewhere (Try On) is scrolled into view in the carousel', (tester) async {
    await pumpScreen(tester);
    expect(find.byKey(const Key('filter-custom3d:mustache')).hitTestable(), findsNothing, reason: 'the last one starts off screen');
    final spec = bundled.firstWhere((s) => s.modelId == 'mustache');
    await container.read(cameraControllerProvider.notifier).selectFilter(spec.toArFilter());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('filter-custom3d:mustache')).hitTestable(), findsOneWidget);
  });

  testWidgets('a downloaded filter shows its preview from the device store; a missing one shows a placeholder and still works', (tester) async {
    final remoteHair = CustomArFilterSpec(
      modelId: 'remote-1',
      name: 'Remote Cut',
      kind: ArFitKind.hair,
      origin: CustomArOrigin.remote,
      thumbnailUrl: 'https://x.supabase.co/storage/v1/object/sign/filter-previews/remote-1/thumbnail-aa.webp?token=T',
      summaryId: 'remote-1',
    );
    await pumpScreen(tester, remote: [remoteHair]);
    await reveal(tester, 'remote-1');
    final tile = find.byKey(const Key('filter-custom3d:remote-1'));
    expect(find.descendant(of: tile, matching: find.byType(FilterPreviewImage)), findsOneWidget);
    expect(previews.requested, hasLength(1), reason: 'asked the store, not the network, for the picture');
    expect(find.descendant(of: tile, matching: find.byIcon(Icons.face_retouching_natural)), findsOneWidget, reason: 'placeholder');
    expect(find.descendant(of: tile, matching: find.text('Remote Cut')), findsOneWidget);
  });
}
