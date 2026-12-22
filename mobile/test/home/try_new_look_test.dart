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
import 'package:snap_filter_app/features/home/presentation/widgets/try_new_look_section.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';

import '../camera/camera_fakes.dart';
import '../camera/camera_kit_test.dart' show FakeCameraKitBridge;
import '../custom_ar/face_tracking/fake_tracking_repository.dart';
import '../custom_ar/prototype/custom_ar_prototype_test.dart' show realProfiles;
import '../custom_ar/renderer/fake_ar_renderer_repository.dart';
import '../support/fakes.dart';
import '../filters/explore_test.dart' show bundledBeard, bundledHair;

/// Home's "Explore Filters": a short row of the 3D looks with their human previews; a tap opens the camera with exactly that model.
void main() {
  late FakeFaceTrackingRepository tracking;
  late FakeArRendererRepository renderer;
  late CameraTestRig rig;
  late InMemoryPreviewImageStore previews;

  final bundled = bundledSpecsFromFitJson((jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>());

  setUp(() {
    tracking = FakeFaceTrackingRepository();
    renderer = FakeArRendererRepository();
    previews = InMemoryPreviewImageStore();
    rig = CameraTestRig(engine: FakeRenderingEngine(), bundled: const [bundledHair, bundledBeard]);
    rig.catalog.categoryList = [];
    rig.catalog.filterList = [];
  });

  Future<void> openHome(WidgetTester tester) async {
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
  }

  testWidgets('Home shows "Explore Filters" with the human previews of the 3D looks and a See All', (tester) async {
    await openHome(tester);
    expect(find.byKey(const Key('home-new-look')), findsOneWidget);
    expect(find.text('Explore Filters'), findsOneWidget);
    expect(find.byKey(const Key('home-new-look-see-all')), findsOneWidget);
    final list = find.byKey(const Key('home-new-look-list'));
    expect(list, findsOneWidget);
    final first = find.byKey(const Key('home-new-look-custom3d:classic_short'));
    expect(first, findsOneWidget);
    expect(tester.widget<FilterPreviewImage>(find.descendant(of: first, matching: find.byType(FilterPreviewImage))).asset, 'assets/models/previews/classic_short.webp');
    expect(find.descendant(of: first, matching: find.text('Classic Short')), findsOneWidget);
    // Not crowded: at most TryNewLookSection.maxLooks previews.
    expect(tester.widgetList(find.descendant(of: list, matching: find.byType(FilterPreviewImage))).length, lessThanOrEqualTo(TryNewLookSection.maxLooks));
  });

  testWidgets('the cards are portrait previews with a 3D AR badge, hairstyles and beards mixed, and need no network', (tester) async {
    rig.catalog
      ..filtersError = const SocketException('offline')
      ..featuredError = const SocketException('offline')
      ..categoriesError = const SocketException('offline');
    await openHome(tester);
    final first = find.byKey(const Key('home-new-look-custom3d:classic_short'));
    expect(first, findsOneWidget, reason: 'bundled looks are there although every API call failed');
    expect(find.descendant(of: first, matching: find.byKey(const Key('source-badge-custom3d'))), findsOneWidget);
    expect(find.descendant(of: first, matching: find.text('Hairstyles')), findsOneWidget);
    final second = find.byKey(const Key('home-new-look-custom3d:light_stubble'));
    expect(second, findsOneWidget, reason: 'a beard follows the first hairstyle');
    expect(tester.getTopLeft(second).dx, greaterThan(tester.getTopLeft(first).dx));
    expect(tester.getSize(first).width, 118);
  });

  testWidgets('tapping a look on Home opens the camera with exactly that 3D model', (tester) async {
    await openHome(tester);
    await tester.tap(find.byKey(const Key('home-new-look-custom3d:textured_crop')));
    await tester.pumpAndSettle();
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 50));
    final container = ProviderScope.containerOf(tester.element(find.byTooltip('Close camera')));
    expect(container.read(cameraControllerProvider).backend, CameraBackend.custom3d);
    expect(container.read(cameraControllerProvider).customActiveIds, {'custom3d:textured_crop'});
    expect(renderer.fitted.map((f) => f.id), ['textured_crop']);
    expect(tracking.startCalls, hasLength(1));
  });

  testWidgets('the carousel scrolls sideways: later looks are off screen first, then reachable, each with its own preview', (tester) async {
    await openHome(tester);
    final lastSpec = TryNewLookSection.mix(bundled).take(TryNewLookSection.maxLooks).last;
    final last = find.byKey(Key('home-new-look-${lastSpec.filterId}'));
    expect(find.byKey(const Key('home-new-look-custom3d:classic_short')).hitTestable(), findsOneWidget);
    expect(last.hitTestable(), findsNothing, reason: 'the twelfth card starts off screen');
    await tester.drag(find.byKey(const Key('home-new-look-list')), const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.widget<FilterPreviewImage>(find.descendant(of: last, matching: find.byType(FilterPreviewImage))).asset, 'assets/models/previews/${lastSpec.modelId}.webp');
    expect(find.byKey(const Key('home-new-look-custom3d:classic_short')).hitTestable(), findsNothing);
  });

  testWidgets('every card maps its portrait to the filter it applies (same id on both sides)', (tester) async {
    await openHome(tester);
    final spec = TryNewLookSection.mix(bundled)[5]; // a card that has to be scrolled to
    await tester.drag(find.byKey(const Key('home-new-look-list')), const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('home-new-look-${spec.filterId}')));
    await tester.pumpAndSettle();
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 50));
    final container = ProviderScope.containerOf(tester.element(find.byTooltip('Close camera')));
    expect(container.read(cameraControllerProvider).customActiveIds, {spec.filterId});
    expect(renderer.fitted.map((f) => f.id), [spec.modelId]);
  });

  testWidgets('See All opens Explore', (tester) async {
    await openHome(tester);
    await tester.tap(find.byKey(const Key('home-new-look-see-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-search')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-3d:classic_short')), findsOneWidget);
  });

  testWidgets('on a phone that cannot run the 3D engine the same section shows the existing 2D filters (same names, same portraits)', (tester) async {
    renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
    await openHome(tester);
    expect(find.text('Explore Filters'), findsOneWidget);
    expect(find.byKey(const Key('home-new-look-custom3d:classic_short')), findsNothing, reason: '3D cards would not work here');
    final card = find.byKey(const Key('home-new-look-bundled-classic_short'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.byKey(const Key('source-badge-overlay2d'))), findsOneWidget, reason: 'honestly labelled 2D');
    expect(tester.widget<FilterPreviewImage>(find.descendant(of: card, matching: find.byType(FilterPreviewImage))).asset, 'assets/models/previews/classic_short.webp');
    await tester.tap(card);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byTooltip('Close camera')));
    expect(container.read(cameraControllerProvider).backend, CameraBackend.overlay);
    expect(container.read(cameraControllerProvider).activeFilter?.id, 'bundled-classic_short', reason: 'the existing 2D filter, unchanged id');
    expect(renderer.fitted, isEmpty);
  });
}
