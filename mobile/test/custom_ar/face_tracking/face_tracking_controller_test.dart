import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/application/face_tracking_controller.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/data/face_tracking_repository.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_config.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';

import 'fake_tracking_repository.dart';
import 'tracking_fixtures.dart';

FaceTrackingFrame frame({int ts = 1, String status = 'tracking', bool found = true}) =>
    FaceTrackingFrame.fromMap(frameEvent(timestampMs: ts, status: status, faceFound: found, raw: found ? 'default' : null, smoothed: found ? 'default' : null));

void main() {
  late FakeFaceTrackingRepository repo;
  late ProviderContainer container;

  FaceTrackingController controller() => container.read(faceTrackingControllerProvider.notifier);
  FaceTrackingState state() => container.read(faceTrackingControllerProvider);

  setUp(() {
    repo = FakeFaceTrackingRepository();
    container = ProviderContainer(overrides: [faceTrackingRepositoryProvider.overrideWithValue(repo)]);
    // Keep the auto-disposed provider alive for the test body.
    container.listen(faceTrackingControllerProvider, (_, _) {});
  });

  tearDown(() => container.dispose());

  test('starts idle, then running after a successful start (front camera by default)', () async {
    expect(state().phase, TrackingPhase.idle);
    await controller().start();
    expect(state().phase, TrackingPhase.running);
    expect(state().facingFront, isTrue);
    expect(repo.startCalls, hasLength(1));
    expect(repo.startCalls.single.front, isTrue);
  });

  test('frames update the state, ready sets the delegate', () async {
    await controller().start();
    repo.pushEvent(const FaceTrackingEvent('ready', delegate: 'cpu', delegateFellBack: true));
    repo.pushFrame(frame(ts: 5));
    await pumpEventQueue();
    expect(state().frame?.timestampMs, 5);
    expect(state().delegate, 'cpu');
    expect(state().delegateFellBack, isTrue);
  });

  test('permission denied / busy / unsupported / unknown map to distinct phases and release listeners', () async {
    final cases = {
      'permission_denied': TrackingPhase.permissionDenied,
      'session_busy': TrackingPhase.busy,
      'unsupported_sdk': TrackingPhase.unavailable,
      'no_camera': TrackingPhase.unavailable,
      'model_failed': TrackingPhase.error,
    };
    for (final e in cases.entries) {
      repo.startFailure = FaceTrackingFailure.fromCode(e.key);
      await controller().start();
      expect(state().phase, e.value, reason: e.key);
      expect(state().errorCode, e.key);
      expect(repo.hasFrameListener, isFalse, reason: 'no leaked subscription after $e');
    }
  });

  test('an unavailable device never calls start', () async {
    repo.availabilityResult = const FaceTrackingAvailability(false, 'unsupported_sdk');
    await controller().start();
    expect(state().phase, TrackingPhase.unavailable);
    expect(state().unavailableReason, 'unsupported_sdk');
    expect(repo.startCalls, isEmpty);
  });

  test('a non-typed exception from start becomes an error phase', () async {
    final bad = _ThrowingRepo();
    final c = ProviderContainer(overrides: [faceTrackingRepositoryProvider.overrideWithValue(bad)]);
    c.listen(faceTrackingControllerProvider, (_, _) {});
    addTearDown(c.dispose);
    await c.read(faceTrackingControllerProvider.notifier).start();
    expect(c.read(faceTrackingControllerProvider).phase, TrackingPhase.error);
  });

  test('stop releases the camera and clears the frame', () async {
    await controller().start();
    repo.pushFrame(frame());
    await pumpEventQueue();
    await controller().stop();
    expect(state().phase, TrackingPhase.idle);
    expect(state().frame, isNull);
    expect(repo.stopCalls, 1);
    expect(repo.hasFrameListener, isFalse);
    // Frames after a stop are ignored.
    repo.pushFrame(frame(ts: 9));
    await pumpEventQueue();
    expect(state().frame, isNull);
  });

  test('disposing the controller stops the native session', () async {
    await controller().start();
    container.dispose();
    await pumpEventQueue();
    expect(repo.stopCalls, greaterThanOrEqualTo(1));
  });

  test('a fatal native error stops the session and reports the code; a non-fatal one is ignored', () async {
    await controller().start();
    repo.pushEvent(const FaceTrackingEvent('error', code: 'minor', fatal: false));
    await pumpEventQueue();
    expect(state().phase, TrackingPhase.running);
    repo.pushEvent(const FaceTrackingEvent('error', code: 'tracker_failed', fatal: true));
    await pumpEventQueue();
    expect(state().phase, TrackingPhase.error);
    expect(state().errorCode, 'tracker_failed');
    expect(repo.stopCalls, greaterThanOrEqualTo(1));
  });

  test('switchCamera restarts with the other facing, only when running and switchable', () async {
    await controller().switchCamera();
    expect(repo.startCalls, isEmpty, reason: 'not running');
    await controller().start();
    await controller().switchCamera();
    expect(repo.startCalls.map((c) => c.front), [true, false]);
    expect(state().facingFront, isFalse);
    expect(state().frame, isNull, reason: 'a restart clears the old frame');

    repo.canSwitch = false;
    await controller().start();
    await controller().switchCamera();
    expect(repo.startCalls, hasLength(3), reason: 'canSwitch=false: no further start');
  });

  test('updateConfig restarts a running session with the new config, and only stores it when idle', () async {
    await controller().updateConfig(const FaceTrackingConfig(graceMs: 400));
    expect(repo.startCalls, isEmpty);
    expect(state().config.graceMs, 400);
    await controller().start();
    expect(repo.startCalls.last.config.graceMs, 400);
    await controller().updateConfig(state().config.copyWith(smoothingEnabled: false));
    expect(repo.startCalls, hasLength(2));
    expect(repo.startCalls.last.config.smoothingEnabled, isFalse);
  });

  test('a start superseded by a stop ends stopped (stale result ignored, camera released)', () async {
    repo.startGate = Completer<void>();
    final starting = controller().start();
    await pumpEventQueue();
    expect(state().phase, TrackingPhase.starting);
    await controller().stop();
    repo.startGate!.complete();
    await starting;
    expect(state().phase, TrackingPhase.idle);
    expect(repo.stopCalls, greaterThanOrEqualTo(2), reason: 'late native start is stopped again');
  });

  test('delivered FPS is measured from arrival times with the injected clock', () async {
    var t = DateTime(2026, 1, 1);
    controller().now = () => t;
    await controller().start();
    for (var i = 0; i < 36; i++) {
      repo.pushFrame(frame(ts: i));
      await pumpEventQueue();
      t = t.add(const Duration(milliseconds: 33));
    }
    // 36 frames at ~30 fps cross one 1 s window.
    expect(state().deliveredFps, inInclusiveRange(25, 35));
  });

  test('invalid frames counted by the repository are surfaced', () async {
    await controller().start();
    repo
      ..markInvalid()
      ..markInvalid()
      ..pushFrame(frame());
    await pumpEventQueue();
    expect(state().invalidFrames, 2);
  });

  test('a lost/held frame without a face keeps the status and no landmarks', () async {
    await controller().start();
    repo.pushFrame(frame(status: 'lost', found: false));
    await pumpEventQueue();
    expect(state().frame?.status, TrackingStatus.lost);
    expect(state().frame?.faceVisible, isFalse);
  });
}

class _ThrowingRepo extends FakeFaceTrackingRepository {
  @override
  Future<FaceTrackingStarted> start({required bool front, required FaceTrackingConfig config}) async => throw StateError('boom');
}
