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

/// Home's "Try Your New Look": a short row of the 3D looks with their human previews; a tap opens the camera with exactly that model.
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
    rig = CameraTestRig(bundled: const [bundledHair, bundledBeard]);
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

  testWidgets('Home shows "Try Your New Look" with the human previews of the 3D looks and a See All', (tester) async {
    await openHome(tester);
    expect(find.byKey(const Key('home-new-look')), findsOneWidget);
    expect(find.text('Try Your New Look'), findsOneWidget);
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

  testWidgets('See All opens Explore', (tester) async {
    await openHome(tester);
    await tester.tap(find.byKey(const Key('home-new-look-see-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('explore-search')), findsOneWidget);
    expect(find.byKey(const Key('explore-card-3d:classic_short')), findsOneWidget);
  });

  testWidgets('no section at all when the 3D engine cannot run: Home is not given an empty block', (tester) async {
    renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
    await openHome(tester);
    expect(find.byKey(const Key('home-new-look')), findsNothing);
    expect(find.text('Try Your New Look'), findsNothing);
  });
}
