import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/data/face_tracking_repository.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_config.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';

import 'tracking_fixtures.dart';

/// Native-to-Flutter event handling: the real MethodChannel/EventChannel code against a mocked native side.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const methods = MethodChannel(faceTrackingChannelName);
  const events = EventChannel(faceTrackingEventsName);

  late List<MethodCall> calls;
  Object? Function(MethodCall) handler = (_) => null;
  MockStreamHandlerEventSink? sink;

  setUp(() {
    calls = [];
    handler = (_) => null;
    sink = null;
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      final r = handler(call);
      if (r is Exception) throw r;
      return r;
    });
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(onListen: (args, s) => sink = s, onCancel: (_) => sink = null),
    );
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  test('availability maps the native answer', () async {
    handler = (_) => {'available': false, 'reason': 'unsupported_sdk', 'sdkInt': 26, 'platform': 'android'};
    final repo = MethodChannelFaceTrackingRepository(supportedPlatform: true);
    final a = await repo.availability();
    expect(a.available, isFalse);
    expect(a.reason, 'unsupported_sdk');
  });

  test('availability is "unavailable" on an unsupported platform without calling native', () async {
    final repo = MethodChannelFaceTrackingRepository(supportedPlatform: false);
    expect((await repo.availability()).available, isFalse);
    expect(calls, isEmpty);
    await expectLater(repo.start(front: true, config: const FaceTrackingConfig()), throwsA(isA<FaceTrackingFailure>()));
    expect(await repo.frames.isEmpty, isTrue);
  });

  test('a missing plugin is reported as unavailable, not a crash', () async {
    messenger.setMockMethodCallHandler(methods, null);
    final repo = MethodChannelFaceTrackingRepository(supportedPlatform: true);
    final a = await repo.availability();
    expect(a.available, isFalse);
    expect(a.reason, 'plugin_missing');
  });

  test('start sends the facing and the full config, and returns the native setup', () async {
    handler = (_) => {'facing': 'back', 'canSwitch': true, 'requestedDelegate': 'gpu'};
    final repo = MethodChannelFaceTrackingRepository(supportedPlatform: true);
    final started = await repo.start(front: false, config: const FaceTrackingConfig(delegate: TrackingDelegate.gpu, graceMs: 300));
    expect(started.facingFront, isFalse);
    expect(started.canSwitch, isTrue);
    expect(started.requestedDelegate, 'gpu');
    final args = calls.single.arguments as Map;
    expect(calls.single.method, 'start');
    expect(args['front'], isFalse);
    expect((args['config'] as Map)['delegate'], 'gpu');
    expect((args['config'] as Map)['graceMs'], 300);
  });

  test('native error codes become typed failures', () async {
    final repo = MethodChannelFaceTrackingRepository(supportedPlatform: true);
    final expected = {
      'permission_denied': FaceTrackingFailureKind.permissionDenied,
      'no_camera': FaceTrackingFailureKind.noCamera,
      'session_busy': FaceTrackingFailureKind.busy,
      'unsupported_sdk': FaceTrackingFailureKind.unsupported,
      'model_failed': FaceTrackingFailureKind.modelFailed,
      'camera_failed': FaceTrackingFailureKind.cameraFailed,
      'something_else': FaceTrackingFailureKind.unknown,
    };
    for (final entry in expected.entries) {
      handler = (_) => PlatformException(code: entry.key);
      try {
        await repo.start(front: true, config: const FaceTrackingConfig());
        fail('should throw');
      } on FaceTrackingFailure catch (e) {
        expect(e.kind, entry.value, reason: entry.key);
        expect(e.code, entry.key);
      }
    }
  });

  test('stop calls native and swallows native errors', () async {
    final repo = MethodChannelFaceTrackingRepository(supportedPlatform: true);
    await repo.stop();
    expect(calls.single.method, 'stop');
    handler = (_) => PlatformException(code: 'boom');
    await repo.stop(); // must not throw
  });

  test('valid frames are delivered, invalid ones are dropped and counted, ready/error go to events', () async {
    final repo = MethodChannelFaceTrackingRepository(supportedPlatform: true);
    final frames = <FaceTrackingFrame>[];
    final evs = <FaceTrackingEvent>[];
    final s1 = repo.frames.listen(frames.add);
    final s2 = repo.events.listen(evs.add);
    await pumpEventQueue();
    expect(sink, isNotNull);

    sink!.success({'type': 'ready', 'schema': 1, 'delegate': 'gpu', 'requestedDelegate': 'gpu', 'delegateFellBack': false});
    sink!.success(frameEvent(timestampMs: 1));
    sink!.success(frameEvent(rotation: 45)); // invalid
    sink!.success('not a map'); // invalid
    sink!.success(frameEvent(status: 'lost', faceFound: false, timestampMs: 2));
    sink!.success({'type': 'error', 'code': 'tracker_X', 'fatal': true});
    await pumpEventQueue();

    expect(frames.map((f) => f.timestampMs), [1, 2]);
    expect(frames.last.status, TrackingStatus.lost);
    expect(repo.invalidFrameCount, 1); // the non-map is not a frame event; the bad rotation is
    expect(evs.map((e) => e.type), ['ready', 'error']);
    expect(evs.first.delegate, 'gpu');
    expect(evs.last.fatal, isTrue);
    expect(evs.last.code, 'tracker_X');
    await s1.cancel();
    await s2.cancel();
  });
}
