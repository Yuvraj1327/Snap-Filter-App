import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/filters/application/filter_providers.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';

import 'camera_fakes.dart';

void main() {
  late FakeCameraService camera;
  late FakeFaceTracker tracker;
  late ProviderContainer container;
  late ProviderSubscription<CameraState> sub;
  late CameraTestRig rig;

  CameraState read() => container.read(cameraControllerProvider);
  CameraScreenController ctl() => container.read(cameraControllerProvider.notifier);

  void build({FakeRenderingEngine? engine}) {
    rig = CameraTestRig(camera: camera, tracker: tracker, engine: engine);
    container = ProviderContainer(overrides: rig.overrides);
    // Keep the auto-dispose provider alive for the whole test.
    sub = container.listen(cameraControllerProvider, (_, _) {});
    addTearDown(() {
      sub.close();
      container.dispose();
    });
  }

  Future<void> pause([int ms = 90]) => Future<void>.delayed(Duration(milliseconds: ms));

  /// Sends a frame and waits past the throttle window so the result lands.
  Future<void> frame() async {
    camera.emitFrame();
    await pause();
  }

  setUp(() {
    camera = FakeCameraService();
    tracker = FakeFaceTracker();
  });

  group('initialisation and permissions', () {
    test('opens the front camera and becomes ready', () async {
      build();
      await ctl().initialize();
      expect(read().phase, CameraPhase.ready);
      expect(read().facing, CameraFacing.front);
      expect(read().canSwitch, isTrue);
      expect(read().supportsFlash, isFalse); // front camera: no flash control
      expect(camera.openedFacings, [CameraFacing.front]);
    });

    test('shows the initialising state while the camera opens', () async {
      camera.openDelay = const Duration(milliseconds: 50);
      build();
      final future = ctl().initialize();
      expect(read().phase, CameraPhase.initializing);
      await future;
      expect(read().phase, CameraPhase.ready);
    });

    test('permission denied -> permissionDenied phase, no tracking', () async {
      camera.openFailure = const CameraFailure(CameraFailureKind.permissionDenied, 'Camera access was denied.');
      build();
      await ctl().initialize();
      expect(read().phase, CameraPhase.permissionDenied);
      expect(read().isReady, isFalse);
    });

    test('granting permission and retrying reaches ready', () async {
      camera.openFailure = const CameraFailure(CameraFailureKind.permissionDenied, 'denied');
      build();
      await ctl().initialize();
      camera.openFailure = null; // user allowed it
      await ctl().initialize();
      expect(read().phase, CameraPhase.ready);
      expect(read().notice, isNull);
    });

    test('restricted, no camera and generic failures map to their phases', () async {
      build();
      camera.openFailure = const CameraFailure(CameraFailureKind.permissionRestricted, 'restricted');
      await ctl().initialize();
      expect(read().phase, CameraPhase.permissionRestricted);

      camera.openFailure = const CameraFailure(CameraFailureKind.noCamera, 'none');
      await ctl().initialize();
      expect(read().phase, CameraPhase.noCamera);

      camera.openFailure = const CameraFailure(CameraFailureKind.unavailable, 'busy');
      await ctl().initialize();
      expect(read().phase, CameraPhase.error);
    });

    test('an unexpected exception becomes a friendly error, not a crash', () async {
      camera.openError = StateError('boom');
      build();
      await ctl().initialize();
      expect(read().phase, CameraPhase.error);
      expect(read().notice, isNull, reason: 'raw exception text is never surfaced');
    });
  });

  group('camera switching', () {
    test('switches front -> back -> front, releasing the previous camera each time', () async {
      build();
      await ctl().initialize();
      await ctl().switchCamera();
      expect(read().facing, CameraFacing.back);
      expect(read().supportsFlash, isTrue);
      await ctl().switchCamera();
      expect(read().facing, CameraFacing.front);
      expect(camera.openedFacings, [CameraFacing.front, CameraFacing.back, CameraFacing.front]);
      expect(camera.maxLiveCameras, 1, reason: 'only one camera may be open at a time');
      expect(read().switching, isFalse);
    });

    test('does nothing when the device has a single camera', () async {
      camera.canSwitch = false;
      build();
      await ctl().initialize();
      await ctl().switchCamera();
      expect(camera.openedFacings, [CameraFacing.front]);
    });

    test('a failure while switching lands on an error state with retry possible', () async {
      build();
      await ctl().initialize();
      camera.openFailure = const CameraFailure(CameraFailureKind.unavailable, 'busy');
      await ctl().switchCamera();
      expect(read().phase, CameraPhase.error);
      expect(read().switching, isFalse);
      camera.openFailure = null;
      await ctl().initialize();
      expect(read().phase, CameraPhase.ready);
    });
  });

  group('flash', () {
    test('cycles off -> auto -> on -> off on the back camera', () async {
      build();
      await ctl().initialize(facing: CameraFacing.back);
      expect(read().supportsFlash, isTrue);
      await ctl().cycleFlash();
      await ctl().cycleFlash();
      await ctl().cycleFlash();
      expect(camera.flashSet, [CameraFlash.auto, CameraFlash.on, CameraFlash.off]);
      expect(read().flash, CameraFlash.off);
    });

    test('is a no-op when unsupported (front camera)', () async {
      build();
      await ctl().initialize();
      await ctl().cycleFlash();
      expect(camera.flashSet, isEmpty);
    });

    test('a flash error disables the control and reports it', () async {
      build();
      await ctl().initialize(facing: CameraFacing.back);
      camera.flashError = Exception('no flash unit');
      await ctl().cycleFlash();
      expect(read().supportsFlash, isFalse);
      expect(read().flash, CameraFlash.off);
      expect(read().notice?.kind, CameraNoticeKind.flashUnavailable);
    });

    test('switching cameras resets flash to off', () async {
      build();
      await ctl().initialize(facing: CameraFacing.back);
      await ctl().cycleFlash();
      await ctl().switchCamera();
      expect(read().flash, CameraFlash.off);
    });
  });

  group('dependencies', () {
    test('opening the camera needs only the camera and tracker (no API client or auth session)', () async {
      // Regression: the controller once watched the filter loader, which pulled in the
      // API client and crashed any screen that mounted the camera without auth.
      container = ProviderContainer(overrides: [
        cameraServiceProvider.overrideWithValue(camera),
        faceTrackerProvider.overrideWithValue(tracker),
      ]);
      sub = container.listen(cameraControllerProvider, (_, _) {});
      addTearDown(() {
        sub.close();
        container.dispose();
      });
      await ctl().initialize();
      expect(read().phase, CameraPhase.ready);
    });
  });

  group('capture and save', () {
    test('no filter: processes the photo (mirrored for the front camera) and saves it', () async {
      build();
      await ctl().initialize(); // front camera
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isTrue);
      expect(rig.processor.normalized, [('/tmp/photo_1.jpg', true)]);
      expect(rig.saver.saved, ['/tmp/photo_1.jpg.n.jpg']);
      expect(read().lastSavedName, outcome.savedName);
      expect(read().capturing, isFalse);
    });

    test('back camera photos are not mirrored', () async {
      build();
      await ctl().initialize(facing: CameraFacing.back);
      await ctl().capture();
      expect(rig.processor.normalized.single.$2, isFalse);
    });

    test('camera failure is reported and the camera stays usable', () async {
      build();
      await ctl().initialize();
      camera.captureFailure = const CameraFailure(CameraFailureKind.unavailable, 'Try again.');
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isFalse);
      expect(outcome.reason, CaptureFailureReason.failed);
      expect(rig.saver.saved, isEmpty);
      expect(read().capturing, isFalse);
      expect(read().isReady, isTrue);
    });

    test('gallery permission denied: nothing saved, outcome points to settings', () async {
      build();
      await ctl().initialize();
      rig.saver.failure =
          const PhotoFailure(PhotoFailureKind.permissionDenied, 'Allow photo access in Settings.');
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isFalse);
      expect(outcome.needsSettings, isTrue);
      expect(read().capturing, isFalse);
    });

    test('storage full is reported with its own message', () async {
      build();
      await ctl().initialize();
      rig.saver.failure = const PhotoFailure(PhotoFailureKind.storageFull, 'Not enough free storage.');
      final outcome = await ctl().capture();
      expect(outcome!.reason, CaptureFailureReason.photo);
      expect(outcome.photoFailure?.kind, PhotoFailureKind.storageFull);
      expect(outcome.needsSettings, isFalse);
    });

    test('processing failure means nothing is saved', () async {
      build();
      await ctl().initialize();
      rig.processor.failure = const PhotoFailure(PhotoFailureKind.invalidImage, 'The photo could not be read.');
      expect((await ctl().capture())!.isSaved, isFalse);
      expect(rig.saver.saved, isEmpty);
    });

    test('is ignored when the camera is not ready', () async {
      camera.openFailure = const CameraFailure(CameraFailureKind.permissionDenied, 'denied');
      build();
      await ctl().initialize();
      expect(await ctl().capture(), isNull);
      expect(camera.captureCount, 0);
    });

    test('a second tap while capturing is ignored (no duplicate photos)', () async {
      build();
      await ctl().initialize();
      final first = ctl().capture();
      expect(await ctl().capture(), isNull);
      await first;
      expect(camera.captureCount, 1);
      expect(rig.saver.saved, hasLength(1));
    });

    test('captured temp files are deleted after saving', () async {
      final dir = Directory.systemTemp.createTempSync('capture_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final raw = File('${dir.path}/raw.jpg')..writeAsBytesSync([1, 2, 3]);
      final processed = File('${dir.path}/raw.jpg.n.jpg')..writeAsBytesSync([1, 2, 3]);
      camera.photoPath = raw.path;
      build();
      await ctl().initialize();
      await ctl().capture();
      await pause(50); // cleanup is deliberately not awaited
      expect(raw.existsSync(), isFalse);
      expect(processed.existsSync(), isFalse);
    });
  });

  group('capture with a filter active', () {
    Future<FakeRenderingEngine> withFilter({bool composites = true}) async {
      final engine = FakeRenderingEngine(composites: composites);
      build(engine: engine);
      await ctl().initialize();
      await ctl().selectFilter(const ArFilter(id: 'f1', name: 'Glasses'));
      expect(read().activeFilter?.id, 'f1');
      return engine;
    }

    test('saves the engine composite, never the raw or processed camera image', () async {
      final engine = await withFilter();
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isTrue);
      expect(engine.composed, ['/tmp/photo_1.jpg']);
      expect(rig.saver.saved, ['/tmp/photo_1.jpg.ar.jpg']);
      expect(rig.processor.normalized, isEmpty, reason: 'composite is already final');
    });

    test('engine that cannot composite: refuses and saves nothing', () async {
      await withFilter(composites: false);
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isFalse);
      expect(outcome.reason, CaptureFailureReason.filterUnsupported);
      expect(rig.saver.saved, isEmpty);
    });

    test('compose failure: refuses and saves nothing (never falls back to the raw photo)', () async {
      final engine = await withFilter();
      engine.composeError = const ArEngineUnavailable('Rendering failed.');
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isFalse);
      expect(rig.saver.saved, isEmpty);
    });

    test('engine returning the raw photo is rejected as not filtered', () async {
      final engine = await withFilter();
      engine.returnRawFromCompose = true;
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isFalse);
      expect(rig.saver.saved, isEmpty);
    });

    test('after switching the filter off, capture goes through normal processing', () async {
      final engine = await withFilter();
      await ctl().selectFilter(null);
      await ctl().capture();
      expect(engine.composed, isEmpty);
      expect(rig.processor.normalized, hasLength(1));
    });
  });

  group('lifecycle', () {
    test('going to the background releases the camera and stops analysis', () async {
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);
      expect(camera.streaming, isTrue);
      await ctl().onBackground();
      expect(read().phase, CameraPhase.paused);
      expect(camera.streaming, isFalse);
      expect(camera.liveCameras, 0, reason: 'camera must be released in the background');
      expect(read().trackingActive, isFalse);
    });

    test('returning to the foreground reopens the same camera', () async {
      build();
      await ctl().initialize(facing: CameraFacing.back);
      await ctl().onBackground();
      await ctl().onForeground();
      expect(read().phase, CameraPhase.ready);
      expect(read().facing, CameraFacing.back);
      expect(camera.liveCameras, 1);
    });

    test('foreground without a prior background does nothing (no permission prompt loop)', () async {
      camera.openFailure = const CameraFailure(CameraFailureKind.permissionDenied, 'denied');
      build();
      await ctl().initialize();
      final opens = camera.openedFacings.length;
      await ctl().onForeground();
      expect(camera.openedFacings.length, opens);
      expect(read().phase, CameraPhase.permissionDenied);
    });

    test('returning from Settings after enabling the permission lets the user in', () async {
      camera.openFailure = const CameraFailure(CameraFailureKind.permissionDenied, 'denied');
      build();
      await ctl().initialize();
      await ctl().onBackground(); // user opens Settings
      camera.openFailure = null; // ...enables the camera...
      await ctl().onForeground(); // ...and comes back
      expect(read().phase, CameraPhase.ready);
    });

    test('a slow open that finishes after backgrounding does not leak the camera', () async {
      camera.openDelay = const Duration(milliseconds: 60);
      build();
      final opening = ctl().initialize();
      await pause(10);
      await ctl().onBackground();
      await opening;
      expect(read().phase, CameraPhase.paused);
      await pause(10);
      expect(camera.liveCameras, 0);
    });
  });

  group('face tracking', () {
    test('does not analyse frames unless something needs them (saves CPU/battery)', () async {
      build();
      await ctl().initialize();
      expect(camera.streaming, isFalse);
      expect(read().trackingActive, isFalse);
      expect(read().trackingStatus, FaceTrackingStatus.idle);
    });

    test('debug overlay starts analysis; turning it off stops it', () async {
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);
      expect(camera.streaming, isTrue);
      expect(read().trackingStatus, FaceTrackingStatus.searching);
      await ctl().setDebugOverlay(false);
      expect(camera.streaming, isFalse);
      expect(read().trackingStatus, FaceTrackingStatus.idle);
      expect(read().faceFrame.faces, isEmpty);
    });

    test('detects a face, then reports loss and recovery', () async {
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);

      await frame(); // no face yet
      expect(read().trackingStatus, FaceTrackingStatus.searching);

      tracker.showFaces(1);
      await frame();
      expect(read().trackingStatus, FaceTrackingStatus.tracking);
      expect(read().faceFrame.faces.single.trackingId, 1);

      tracker.showFaces(0);
      await frame(); // dropout within the grace period keeps "tracking"
      expect(read().trackingStatus, FaceTrackingStatus.tracking);

      await pause(650); // grace period elapses
      await frame();
      expect(read().trackingStatus, FaceTrackingStatus.lost);

      tracker.showFaces(1);
      await frame(); // recovery
      expect(read().trackingStatus, FaceTrackingStatus.tracking);
    });

    test('multiple faces are passed through', () async {
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);
      tracker.showFaces(3);
      await frame();
      expect(read().faceFrame.faces, hasLength(3));
    });

    test('only one frame is analysed at a time and frames inside the throttle window are dropped', () async {
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);
      camera.emitFrame();
      camera.emitFrame();
      camera.emitFrame();
      await pause();
      expect(tracker.processed, 1);
    });

    test('a failing frame does not break tracking', () async {
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);
      tracker.error = Exception('native hiccup');
      await frame();
      expect(read().isReady, isTrue);
      tracker.error = null;
      tracker.showFaces(1);
      await frame();
      expect(read().trackingStatus, FaceTrackingStatus.tracking);
    });

    test('frames that arrive after switching cameras are ignored', () async {
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);
      tracker.showFaces(1);
      await ctl().switchCamera();
      // New camera: analysis restarts from "searching", not stale "tracking".
      expect(read().trackingStatus, anyOf(FaceTrackingStatus.searching, FaceTrackingStatus.idle));
    });

    test('analysis that cannot start is reported without crashing', () async {
      camera.startFramesError = Exception('stream unsupported');
      build();
      await ctl().initialize();
      await ctl().setDebugOverlay(true);
      expect(read().trackingActive, isFalse);
      expect(read().notice?.kind, CameraNoticeKind.trackingUnavailable);
      expect(read().isReady, isTrue);
    });
  });

  group('filters with the unconfigured AR engine', () {
    test('activating a filter is refused honestly, nothing is downloaded, camera keeps working', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(const ArFilter(id: 'x', name: 'Test'));
      expect(read().activeFilter, isNull);
      expect(read().notice?.kind, CameraNoticeKind.engineUnavailable);
      expect(read().isReady, isTrue);
      expect(read().trackingActive, isFalse);
      expect(rig.loader.requested, isEmpty, reason: 'no point downloading what cannot be shown');
    });

    test('clearing the filter is always allowed', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(null);
      expect(read().activeFilter, isNull);
      expect(read().notice, isNull);
    });

    test('capture still works without a filter', () async {
      build();
      await ctl().initialize();
      expect((await ctl().capture())!.isSaved, isTrue);
    });
  });

  group('filter selection with a rendering engine', () {
    late FakeRenderingEngine engine;
    const a = ArFilter(id: 'a', name: 'Alpha');
    const b = ArFilter(id: 'b', name: 'Beta');

    setUp(() => engine = FakeRenderingEngine());

    test('downloads the asset, applies it live and starts face tracking', () async {
      build(engine: engine);
      await ctl().initialize();
      await ctl().selectFilter(a);
      expect(read().activeFilter?.id, 'a');
      expect(read().loadingFilterId, isNull);
      expect(engine.applied.last.$1?.id, 'a');
      expect(engine.applied.last.$2, '/cache/a.asset');
      expect(read().trackingActive, isTrue);
      expect(camera.liveCameras, 1);
      expect(camera.openedFacings, hasLength(1), reason: 'applying a filter must not restart the camera');
    });

    test('switching filters changes the active one without reopening the camera', () async {
      build(engine: engine);
      await ctl().initialize();
      await ctl().selectFilter(a);
      await ctl().selectFilter(b);
      expect(read().activeFilter?.id, 'b');
      expect(camera.openedFacings, hasLength(1));
      expect(camera.closeCount, 1, reason: 'only the close inside open()');
    });

    test('loading state is visible while the asset downloads', () async {
      rig = CameraTestRig(camera: camera, tracker: tracker, engine: engine);
      build(engine: engine);
      await ctl().initialize();
      rig.loader.delays['a'] = const Duration(milliseconds: 40);
      final f = ctl().selectFilter(a);
      await pause(5);
      expect(read().loadingFilterId, 'a');
      await f;
      expect(read().loadingFilterId, isNull);
    });

    test('rapid taps: the last choice wins even if an earlier download finishes later', () async {
      build(engine: engine);
      await ctl().initialize();
      rig.loader.delays['a'] = const Duration(milliseconds: 60);
      final first = ctl().selectFilter(a);
      await pause(5);
      await ctl().selectFilter(b);
      await first;
      expect(read().activeFilter?.id, 'b');
      expect(engine.applied.where((e) => e.$1?.id == 'a'), isEmpty);
    });

    test('download failure keeps the previous filter and explains', () async {
      build(engine: engine);
      await ctl().initialize();
      await ctl().selectFilter(a);
      rig.loader.failures['b'] = const AppException.network();
      await ctl().selectFilter(b);
      expect(read().activeFilter?.id, 'a');
      expect(read().notice?.kind, CameraNoticeKind.filterOffline);
      expect(read().notice?.filterName, b.name);
      expect(read().loadingFilterId, isNull);
    });

    test('a filter disabled on the server (404) is reported and the catalog refreshes', () async {
      build(engine: engine);
      await ctl().initialize();
      final revision = container.read(filtersRevisionProvider);
      rig.loader.failures['b'] = const AppException.unknown(404);
      await ctl().selectFilter(b);
      expect(read().activeFilter, isNull);
      expect(read().notice?.kind, CameraNoticeKind.filterGone);
      expect(container.read(filtersRevisionProvider), revision + 1);
    });

    test('engine failing to load the asset keeps the camera running', () async {
      build(engine: engine);
      await ctl().initialize();
      engine.applyError = const ArEngineUnavailable('Bad asset.');
      await ctl().selectFilter(a);
      expect(read().activeFilter, isNull);
      expect(read().notice?.kind, CameraNoticeKind.engineUnavailable);
      expect(read().isReady, isTrue);
    });

    test('unexpected engine error is contained', () async {
      build(engine: engine);
      await ctl().initialize();
      engine.applyError = StateError('boom');
      await ctl().selectFilter(a);
      expect(read().activeFilter, isNull);
      expect(read().notice?.kind, CameraNoticeKind.filterApplyFailed);
      expect(read().isReady, isTrue);
    });

    test('clearing removes the filter and stops face tracking', () async {
      build(engine: engine);
      await ctl().initialize();
      await ctl().selectFilter(a);
      await ctl().selectFilter(null);
      expect(read().activeFilter, isNull);
      expect(read().trackingActive, isFalse);
      expect(engine.applied.last.$1, isNull);
    });

    test('tracking loss with a filter active is surfaced and recovers when the face returns', () async {
      build(engine: engine);
      await ctl().initialize();
      await ctl().selectFilter(a);
      tracker.showFaces(1);
      await frame();
      expect(read().trackingStatus, FaceTrackingStatus.tracking);
      tracker.showFaces(0);
      await frame();
      await pause(650); // past the stabilizer's 600 ms grace period
      await frame();
      expect(read().trackingStatus, FaceTrackingStatus.lost);
      expect(read().activeFilter?.id, 'a', reason: 'the filter stays selected through tracking loss');
      tracker.showFaces(1);
      await frame();
      expect(read().trackingStatus, FaceTrackingStatus.tracking);
    });

    test('face results are forwarded to the engine', () async {
      build(engine: engine);
      await ctl().initialize();
      await ctl().selectFilter(a);
      tracker.showFaces(1);
      await frame();
      expect(engine.faces, isNotEmpty);
    });

    test('selection is ignored while a photo is being captured', () async {
      build(engine: engine);
      await ctl().initialize();
      final cap = ctl().capture();
      await ctl().selectFilter(a);
      await cap;
      expect(read().activeFilter, isNull);
    });
  });
}
