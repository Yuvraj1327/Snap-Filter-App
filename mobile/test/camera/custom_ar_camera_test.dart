import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/data/face_tracking_repository.dart';
import 'package:snap_filter_app/features/filters/domain/explore_filter.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_camera_service.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';

import '../custom_ar/face_tracking/fake_tracking_repository.dart';
import '../custom_ar/prototype/custom_ar_prototype_test.dart' show realProfiles;
import '../custom_ar/renderer/fake_ar_renderer_repository.dart';
import '../support/fakes.dart';
import 'camera_fakes.dart';
import 'camera_kit_test.dart' show FakeCameraKitBridge;

/// The custom 3D engine (phase 4) behind the existing camera screen: it is its own engine, chosen only on request, it never
/// shares a camera with the 2D plugin or Camera Kit, and hair and beard are two independent slots. The native side is replaced
/// by fakes; real rendering is verified on a device / emulator (docs/CUSTOM_AR_PROTOTYPE.md).
void main() {
  late FakeCameraService camera;
  late FakeCameraKitBridge bridge;
  late FakeFaceTrackingRepository tracking;
  late FakeArRendererRepository renderer;
  late CustomArEngine engine;
  late ProviderContainer container;
  late CameraTestRig rig;

  CameraState read() => container.read(cameraControllerProvider);
  CameraScreenController ctl() => container.read(cameraControllerProvider.notifier);

  final hair = CustomArCatalog.classicShort.toArFilter();
  final beard = CustomArCatalog.shortBoxedBeard.toArFilter();

  List<Override> overrides() {
    rig = CameraTestRig(camera: camera, tracker: FakeFaceTracker(), engine: FakeRenderingEngine());
    engine = CustomArEngine(renderer: renderer, loadProfiles: () async => realProfiles());
    return [
      ...rig.overrides,
      cameraKitBridgeProvider.overrideWithValue(bridge),
      customArCameraServiceProvider.overrideWithValue(CustomArCameraService(tracking: tracking, renderer: renderer)),
      customArEngineProvider.overrideWithValue(engine),
    ];
  }

  void build() {
    container = ProviderContainer(overrides: overrides());
    final sub = container.listen(cameraControllerProvider, (_, _) {});
    addTearDown(() {
      sub.close();
      container.dispose();
    });
  }

  setUp(() {
    camera = FakeCameraService();
    bridge = FakeCameraKitBridge();
    tracking = FakeFaceTrackingRepository();
    renderer = FakeArRendererRepository();
  });

  group('engine choice', () {
    test('3D AR is the main camera: it is the default whenever the custom engine can run', () async {
      build();
      await ctl().initialize();
      expect(read().backend, CameraBackend.custom3d);
      expect(read().customAvailable, isTrue);
      expect(tracking.startCalls, hasLength(1));
      expect(bridge.live, isFalse, reason: 'Camera Kit is not opened behind the 3D camera');
    });

    test('when the custom engine cannot run, the camera falls back to Camera Kit as before', () async {
      renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
      build();
      await ctl().initialize();
      expect(read().backend, CameraBackend.cameraKit);
      expect(tracking.startCalls, isEmpty);
    });

    test('the custom engine is never offered when native tracking or the renderer is missing', () async {
      renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
      build();
      await ctl().initialize();
      expect(read().customAvailable, isFalse);
      await ctl().useBackend(CameraBackend.custom3d);
      expect(read().backend, CameraBackend.cameraKit, reason: 'refused, nothing switched');
    });

    test('switching to 3D closes the other camera first, opens only the native tracking camera, and never two at once', () async {
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.cameraKit);
      expect(bridge.live, isTrue);
      await ctl().useBackend(CameraBackend.custom3d);
      expect(read().phase, CameraPhase.ready);
      expect(read().backend, CameraBackend.custom3d);
      expect(bridge.live, isFalse, reason: 'Camera Kit released');
      expect(camera.liveCameras, 0, reason: 'the Flutter camera plugin stays closed');
      expect(tracking.startCalls, hasLength(2));
      expect(tracking.startCalls.last.config.fullDetail, isFalse);
      expect(ctl().previewFillsViewport, isTrue);
      expect(read().trackingActive, isFalse, reason: 'no ML Kit frames for the custom engine');
      expect(read().supportsFlash, isFalse);
    });

    test('switching back to 2D / Snap AR stops native tracking and clears the 3D filters', () async {
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.custom3d);
      renderer.pushReady();
      await pumpEventQueue();
      await ctl().selectFilter(hair);
      expect(read().customActiveIds, {hair.id});
      await ctl().useBackend(CameraBackend.overlay);
      expect(read().backend, CameraBackend.overlay);
      expect(tracking.stopCalls, greaterThanOrEqualTo(1));
      expect(read().activeFilter, isNull);
      expect(read().customActiveIds, isEmpty);
      expect(engine.active, isEmpty);
      expect(camera.liveCameras, 1);
      await ctl().useBackend(CameraBackend.cameraKit);
      expect(read().backend, CameraBackend.cameraKit);
      expect(camera.liveCameras, 0);
      expect(tracking.startCalls, hasLength(1));
    });

    test('a native camera error shows the normal camera error / permission screens, not a silent fallback', () async {
      tracking.startFailure = FaceTrackingFailure.fromCode('permission_denied');
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.custom3d);
      expect(read().phase, CameraPhase.permissionDenied);
    });
  });

  group('Try On from Explore', () {
    TryOnRequest request(ArFilter f) => TryOnRequest(filter: f, source: FilterSource.custom3d);

    test('Try On a 3D model opens only the custom engine and shows that model, without restarting the camera when switching', () async {
      build();
      await ctl().startWith(request(hair));
      renderer.pushReady();
      await pumpEventQueue();
      expect(read().backend, CameraBackend.custom3d);
      expect(bridge.live, isFalse, reason: 'Camera Kit is not used');
      expect(camera.liveCameras, 0);
      expect(tracking.startCalls, hasLength(1));
      expect(renderer.fitted.map((f) => f.id), ['classic_short']);
      expect(read().customActiveIds, {hair.id});
      // Another model from Explore while the camera is open: same session, no new camera.
      await ctl().tryOn(request(beard));
      expect(tracking.startCalls, hasLength(1), reason: 'the camera was not restarted');
      expect(renderer.fitted.map((f) => f.id), ['classic_short', 'short_boxed_beard']);
      expect(read().customActiveIds, {hair.id, beard.id});
    });

    test('when the custom engine cannot run, the user is told and the 2D camera is not replaced by a fake 3D result', () async {
      renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
      build();
      await ctl().startWith(request(hair));
      expect(read().backend, isNot(CameraBackend.custom3d));
      expect(read().notice?.kind, CameraNoticeKind.customUnavailable);
      expect(read().customActiveIds, isEmpty);
      expect(renderer.fitted, isEmpty);
    });

    test('a photo can still be captured with a 3D model on (the composite is made natively)', () async {
      build();
      await ctl().startWith(request(hair));
      renderer.pushReady();
      await pumpEventQueue();
      final outcome = await ctl().capture();
      expect(renderer.composites, 1);
      expect(outcome!.isSaved, isTrue);
    });
  });

  group('hair and beard', () {
    Future<void> openCustom() async {
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.custom3d);
      renderer.pushReady();
      await pumpEventQueue();
    }

    test('both can be on together, each loads its own model, and no 2D asset is downloaded', () async {
      await openCustom();
      await ctl().selectFilter(hair);
      await ctl().selectFilter(beard);
      expect(renderer.fitted.map((f) => f.id), ['classic_short', 'short_boxed_beard']);
      expect(read().customActiveIds, {hair.id, beard.id});
      expect(read().activeFilter?.id, beard.id);
      expect(rig.loader.requested, isEmpty);
      expect(camera.startFramesCount, 0);
    });

    test('tapping the active one removes just that one; "None" clears both', () async {
      await openCustom();
      await ctl().selectFilter(hair);
      await ctl().selectFilter(beard);
      await ctl().selectFilter(hair);
      expect(read().customActiveIds, {beard.id});
      expect(renderer.slotUnloads, ['hair']);
      await ctl().selectFilter(hair);
      await ctl().selectFilter(null);
      expect(read().customActiveIds, isEmpty);
      expect(read().activeFilter, isNull);
      expect(renderer.slotUnloads.last, isNull);
    });

    test('a model that fails to load is taken off again and the user is told', () async {
      await openCustom();
      renderer.loadFailure = const RendererFailure('invalid_model');
      await ctl().selectFilter(beard);
      await pumpEventQueue();
      expect(read().customActiveIds, isEmpty);
      expect(read().activeFilter, isNull);
      expect(read().notice?.kind, CameraNoticeKind.filterApplyFailed);
      expect(read().notice?.filterName, 'Short Boxed Beard');
      expect(read().loadingFilterId, isNull);
    });

    test('filters survive a trip to the background: the camera reopens and they are loaded again once, not toggled off', () async {
      await openCustom();
      await ctl().selectFilter(hair);
      await ctl().onBackground();
      expect(read().phase, CameraPhase.paused);
      expect(tracking.stopCalls, greaterThanOrEqualTo(1));
      await ctl().onForeground();
      expect(read().phase, CameraPhase.ready);
      expect(read().customActiveIds, {hair.id}, reason: 'restoring must not toggle the filter off');
      renderer.fitted.clear();
      renderer.pushReady();
      await pumpEventQueue();
      expect(renderer.fitted.map((f) => f.id), ['classic_short']);
      expect(camera.liveCameras, 0);
    });

    test('flipping the camera keeps the filters and never opens a second camera', () async {
      await openCustom();
      await ctl().selectFilter(hair);
      await ctl().switchCamera();
      expect(tracking.startCalls.map((c) => c.front), [true, false]);
      expect(read().customActiveIds, {hair.id});
      expect(camera.liveCameras, 0);
    });
  });

  group('photo capture', () {
    test('saves the natively composited image (preview + 3D), exactly as produced', () async {
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.custom3d);
      renderer.pushReady();
      await pumpEventQueue();
      await ctl().selectFilter(hair);
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isTrue);
      expect(renderer.composites, 1);
      expect(rig.saver.saved, ['/tmp/composite.jpg'], reason: 'the composite, not a raw frame');
      expect(rig.processor.normalized, isEmpty, reason: 'nothing is re-processed (it is already upright and mirrored)');
      expect(read().capturing, isFalse);
    });

    test('when the composite cannot be made nothing is saved (never the raw frame)', () async {
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.custom3d);
      renderer.compositeFailure = const RendererFailure('no_preview');
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isFalse);
      expect(outcome.reason, CaptureFailureReason.failed);
      expect(rig.saver.saved, isEmpty);
    });
  });

  group('developer overlay', () {
    test('turning it on asks native for landmark arrays and the renderer numbers; off turns both off', () async {
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.custom3d);
      renderer.pushReady();
      await pumpEventQueue();
      await ctl().setDebugOverlay(true);
      expect(tracking.detailCalls.last, isTrue);
      expect(renderer.debugCalls.last, isTrue);
      await ctl().setDebugOverlay(false);
      expect(tracking.detailCalls.last, isFalse);
      expect(renderer.debugCalls.last, isFalse);
    });
  });

  group('camera screen', () {
    Future<void> pumpScreen(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          ...overrides(),
        ],
        child: const MaterialApp(home: CameraScreen()),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('3D AR is the main source: it is selected first, next to 2D / Snap AR, lists the two filters, and each toggles on its own', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('camera-source-2d')), findsOneWidget);
      expect(find.byKey(const Key('camera-source-snap')), findsOneWidget);
      expect(find.byKey(const Key('camera-source-3d')), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const Key('camera-source-3d'))).dx,
          lessThan(tester.getTopLeft(find.byKey(const Key('camera-source-2d'))).dx),
          reason: '3D AR comes first');
      expect(find.byKey(const Key('custom-filter-strip')), findsOneWidget);
      expect(find.byKey(const Key('category-list')), findsNothing, reason: '2D chips are not shown');
      expect(find.byKey(const Key('filter-custom3d:classic_short')), findsOneWidget);
      expect(find.byKey(const Key('filter-custom3d:short_boxed_beard')), findsOneWidget);
      expect(find.text('Classic Short'), findsOneWidget);
      expect(find.text('Short Boxed Beard'), findsOneWidget);

      renderer.pushReady();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.byKey(const Key('filter-custom3d:classic_short')));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.byKey(const Key('filter-custom3d:short_boxed_beard')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(renderer.fitted.map((f) => f.slot), ['hair', 'beard']);

      await tester.tap(find.byKey(const Key('filter-none')));
      await tester.pump(const Duration(milliseconds: 20));
      expect(renderer.slotUnloads.last, isNull);
    });

    testWidgets('no 3D chip when the custom engine cannot run: the existing 2D / Snap AR switch is unchanged', (tester) async {
      renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('camera-source-3d')), findsNothing);
      expect(find.byKey(const Key('camera-source-snap')), findsOneWidget);
    });
  });
}
