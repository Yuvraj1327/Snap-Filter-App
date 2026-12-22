import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/data/ar_renderer_repository.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_model_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_transform.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';

import '../face_tracking/tracking_fixtures.dart';

/// Native-to-Flutter communication for the renderer: the real MethodChannel/EventChannel code against a mocked native side.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const methods = MethodChannel(arRendererChannelName);
  const events = EventChannel(arRendererEventsName);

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
    messenger.setMockStreamHandler(events, MockStreamHandler.inline(onListen: (args, s) => sink = s, onCancel: (_) => sink = null));
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  Map<String, Object?> nativeLoadResult({String id = 'goatee', Object? loadMs = 142.5}) => {
        'id': id,
        'loadMs': loadMs,
        'readMs': 4.0,
        'parseMs': 31.0,
        'entities': 4,
        'renderables': 2,
        'center': [0.0, -0.1, 0.05],
        'halfExtent': [0.04, 0.06, 0.04],
      };

  test('availability maps the native answer, and an unsupported platform never calls native', () async {
    handler = (_) => {'available': false, 'reason': 'unsupported_gles', 'glEsVersion': '2.0', 'filamentVersion': '1.75.1'};
    final a = await MethodChannelArRendererRepository(supportedPlatform: true).availability();
    expect(a.available, isFalse);
    expect(a.reason, 'unsupported_gles');
    expect(a.glEsVersion, '2.0');
    calls.clear();
    final b = MethodChannelArRendererRepository(supportedPlatform: false);
    expect((await b.availability()).available, isFalse);
    await expectLater(b.loadModel(ArModelCatalog.goatee), throwsA(isA<RendererFailure>()));
    expect(await b.stats.isEmpty, isTrue);
    expect(calls, isEmpty);
  });

  test('a missing plugin is reported as unavailable, not a crash', () async {
    messenger.setMockMethodCallHandler(methods, null);
    final a = await MethodChannelArRendererRepository(supportedPlatform: true).availability();
    expect(a.available, isFalse);
    expect(a.reason, 'plugin_missing');
  });

  test('loadModel sends the asset key and returns the parsed native result', () async {
    handler = (_) => nativeLoadResult();
    final repo = MethodChannelArRendererRepository(supportedPlatform: true);
    final r = await repo.loadModel(ArModelCatalog.goatee, recenter: true);
    expect(calls.single.method, 'loadModel');
    expect(calls.single.arguments, {'id': 'goatee', 'asset': 'assets/models/3d/goatee.glb', 'recenter': true});
    expect(r.id, 'goatee');
    expect(r.loadMs, 142.5);
    expect(r.renderables, 2);
    expect(r.center, [0.0, -0.1, 0.05]);
  });

  test('loadModelFile sends a file path instead of an asset key', () async {
    handler = (_) => nativeLoadResult(id: 'x');
    await MethodChannelArRendererRepository(supportedPlatform: true).loadModelFile(id: 'x', path: '/data/user/0/app/files/x.glb');
    expect(calls.single.arguments, {'id': 'x', 'file': '/data/user/0/app/files/x.glb', 'recenter': false});
  });

  test('native error codes (missing, corrupt, superseded...) become RendererFailure with the same code', () async {
    final repo = MethodChannelArRendererRepository(supportedPlatform: true);
    for (final code in ['model_missing', 'model_invalid', 'model_too_large', 'model_load_failed', 'renderer_not_ready', 'superseded']) {
      handler = (_) => PlatformException(code: code, message: 'native said $code');
      await expectLater(
        repo.loadModel(ArModelCatalog.mustache),
        throwsA(isA<RendererFailure>().having((e) => e.code, 'code', code).having((e) => e.isSuperseded, 'superseded', code == 'superseded')),
      );
    }
  });

  test('an unreadable native result is a bad_response failure, never a half-filled object', () async {
    final repo = MethodChannelArRendererRepository(supportedPlatform: true);
    for (final bad in <Object?>[null, 'nope', nativeLoadResult(loadMs: 'fast'), nativeLoadResult()..['center'] = [1.0]]) {
      handler = (_) => bad;
      await expectLater(repo.loadModel(ArModelCatalog.goatee), throwsA(isA<RendererFailure>().having((e) => e.code, 'code', 'bad_response')));
    }
  });

  test('a load that never answers times out with model_load_timeout', () async {
    // Never completes: the mock handler returns a future that does not resolve.
    messenger.setMockMethodCallHandler(methods, (call) => Future<Object?>.delayed(const Duration(seconds: 5)));
    final repo = MethodChannelArRendererRepository(supportedPlatform: true, loadTimeout: const Duration(milliseconds: 50));
    await expectLater(repo.loadModel(ArModelCatalog.goatee), throwsA(isA<RendererFailure>().having((e) => e.code, 'code', 'model_load_timeout')));
  });

  test('setTransform sends the 16 column-major numbers; a native rejection surfaces as invalid_transform', () async {
    final repo = MethodChannelArRendererRepository(supportedPlatform: true);
    await repo.setTransform(ArTransform3D.fromTrs(position: const ArVec3(0.1, 0.2, -0.5), scale: 2));
    final m = (calls.single.arguments as Map)['matrix'] as Float64List;
    expect(calls.single.method, 'setTransform');
    expect(m, hasLength(16));
    expect(m.sublist(12), [0.1, 0.2, -0.5, 1]);
    expect(m[0], closeTo(2, 1e-12));
    handler = (_) => PlatformException(code: 'invalid_transform');
    await expectLater(repo.setTransform(ArTransform3D.identity), throwsA(isA<RendererFailure>().having((e) => e.code, 'code', 'invalid_transform')));
  });

  test('setHeadPose sends MediaPipe\'s own matrix in centimetres with its timestamp; null clears it', () async {
    final repo = MethodChannelArRendererRepository(supportedPlatform: true);
    final frame = FaceTrackingFrame.fromMap(frameEvent(timestampMs: 777, smoothed: channelMap(landmarks: landmarkData(), matrix: yawMatrix(20, tx: 5, ty: 1, tz: -40), pose: poseMap(yaw: 20))));
    final input = HeadPoseInput.fromFrame(frame)!;
    await repo.setHeadPose(input);
    final args = calls.last.arguments as Map;
    expect(args['units'], 'cm');
    expect(args['timestampMs'], 777);
    expect(args['confidence'], isNull);
    expect((args['matrix'] as Float64List)[12], closeTo(5, 1e-4));
    expect((args['matrix'] as Float64List)[14], closeTo(-40, 1e-4));
    await repo.setHeadPose(null);
    expect((calls.last.arguments as Map)['matrix'], isNull);
  });

  test('simple calls pass their arguments', () async {
    final repo = MethodChannelArRendererRepository(supportedPlatform: true);
    await repo.setVisible(false);
    await repo.setMirrored(true);
    await repo.setActive(false);
    await repo.setRecenter(true);
    await repo.unloadModel();
    await repo.configure(fovY: 63, lightIntensity: 1.5);
    await repo.configure();
    expect(calls.map((c) => c.method), ['setVisible', 'setMirrored', 'setActive', 'setRecenter', 'unloadModel', 'configure', 'configure']);
    expect(calls[0].arguments, {'visible': false});
    expect(calls[1].arguments, {'mirrored': true});
    expect(calls[2].arguments, {'active': false});
    expect(calls[3].arguments, {'recenter': true});
    expect(calls[5].arguments, {'fovY': 63.0, 'lightIntensity': 1.5});
    expect(calls[6].arguments, <String, Object?>{});
  });

  test('ready, stats and error events are parsed; malformed ones are dropped', () async {
    final repo = MethodChannelArRendererRepository(supportedPlatform: true);
    final ready = <RendererReady>[];
    final stats = <RendererStats>[];
    final errors = <RendererErrorEvent>[];
    final subs = [repo.ready.listen(ready.add), repo.stats.listen(stats.add), repo.errors.listen(errors.add)];
    await Future<void>.delayed(Duration.zero);
    expect(sink, isNotNull, reason: 'one shared native subscription');

    sink!.success({'type': 'ready', 'backend': 'OPENGL', 'featureLevel': 'FEATURE_LEVEL_1', 'width': 1080, 'height': 2200});
    sink!.success({'type': 'ready', 'backend': 7}); // malformed
    sink!.success({'type': 'stats', 'fps': 59.8, 'avgFrameMs': 2.1, 'maxFrameMs': 6.0, 'totalFrames': 120, 'skipped': 1, 'nativeHeapMb': 210.5, 'modelLoaded': true, 'loading': false, 'poseUpdates': 5});
    sink!.success({'type': 'stats', 'fps': 'fast'}); // malformed
    sink!.success({'type': 'stats', 'fps': double.nan, 'avgFrameMs': 1.0, 'maxFrameMs': 1.0, 'totalFrames': 1}); // non-finite
    sink!.success({'type': 'error', 'code': 'renderer_error', 'fatal': false, 'detail': 'IllegalStateException: x'});
    sink!.success('not a map');
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(ready.single.backend, 'OPENGL');
    expect(ready.single.width, 1080);
    expect(stats.single.fps, 59.8);
    expect(stats.single.modelLoaded, isTrue);
    expect(stats.single.poseUpdates, 5);
    expect(errors.single.code, 'renderer_error');
    expect(errors.single.fatal, isFalse);
    expect(errors.single.detail, contains('IllegalState'));
    for (final s in subs) {
      await s.cancel();
    }
  });
}
