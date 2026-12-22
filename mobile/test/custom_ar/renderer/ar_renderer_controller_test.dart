import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/application/ar_renderer_controller.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_model_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_transform.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';

import '../face_tracking/tracking_fixtures.dart';
import 'fake_ar_renderer_repository.dart';

Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  late FakeArRendererRepository repo;
  late ProviderContainer container;
  AssetBytesLoader loader = readAssetFromDisk;

  ProviderContainer make() {
    final c = ProviderContainer(overrides: [
      arRendererRepositoryProvider.overrideWithValue(repo),
      assetBytesLoaderProvider.overrideWithValue((p) => loader(p)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  ArRendererState read() => container.read(arRendererControllerProvider);
  ArRendererController ctl() => container.read(arRendererControllerProvider.notifier);

  /// Keeps the auto-dispose provider alive and returns once the first availability check settled.
  Future<void> open({bool ready = true}) async {
    container.listen(arRendererControllerProvider, (_, _) {});
    await pause();
    if (ready) {
      repo.pushReady();
      await pause();
    }
  }

  setUp(() {
    repo = FakeArRendererRepository();
    loader = readAssetFromDisk;
    container = make();
  });

  test('renderer initialization: starting, then ready once the native surface reports in', () async {
    await open(ready: false);
    expect(read().phase, RendererPhase.starting);
    repo.pushReady(const RendererReady(backend: 'OPENGL', featureLevel: 'FEATURE_LEVEL_1', width: 1080, height: 2200));
    await pause();
    expect(read().phase, RendererPhase.ready);
    expect(read().ready?.backend, 'OPENGL');
    expect(read().ready?.width, 1080);
  });

  test('an unavailable device (no OpenGL ES 3) is reported with its reason', () async {
    repo.availabilityResult = const RendererAvailability(false, reason: 'unsupported_gles');
    await open(ready: false);
    expect(read().phase, RendererPhase.unavailable);
    expect(read().unavailableReason, 'unsupported_gles');
  });

  test('model loading: selecting a model inspects it in Dart, loads it natively and exposes the load time', () async {
    await open();
    await ctl().selectModel(ArModelCatalog.fullBeard);
    expect(repo.loads.single.id, 'full_beard');
    expect(read().loading, isFalse);
    expect(read().loaded?.id, 'full_beard');
    expect(read().loaded?.loadMs, 120);
    expect(read().report?.meshes, hasLength(2));
    expect(read().report?.images.map((i) => i.width), [256, 1024]);
    expect(read().loadErrorCode, isNull);
  });

  test('every one of the ten models can be selected and loads', () async {
    await open();
    for (final m in ArModelCatalog.all) {
      await ctl().selectModel(m);
      expect(read().loaded?.id, m.id, reason: m.id);
      expect(read().report, isNotNull, reason: m.id);
    }
    expect(repo.loads.map((l) => l.id), ArModelCatalog.all.map((m) => m.id));
  });

  test('a model chosen before the surface is ready loads as soon as it is', () async {
    await open(ready: false);
    await ctl().selectModel(ArModelCatalog.goatee);
    expect(repo.loads, isEmpty);
    expect(read().loading, isTrue);
    expect(read().report, isNotNull, reason: 'the Dart-side inspection does not need the surface');
    repo.pushReady();
    await pause();
    await pause();
    expect(repo.loads.single.id, 'goatee');
    expect(read().loaded?.id, 'goatee');
  });

  test('model switching: the newest choice wins even when an older load finishes last', () async {
    await open();
    repo.loadGates = {'classic_short': Completer<void>()};
    final first = ctl().selectModel(ArModelCatalog.classicShort);
    await pause();
    await pause();
    final second = ctl().selectModel(ArModelCatalog.sidePart);
    await second;
    expect(read().loaded?.id, 'side_part');
    repo.loadGates['classic_short']!.complete();
    await first;
    expect(read().selected, ArModelCatalog.sidePart);
    expect(read().loaded?.id, 'side_part', reason: 'the slow older load must not overwrite the newer one');
    expect(read().loadErrorCode, isNull);
  });

  test('a native "superseded" answer is silent, not shown as an error', () async {
    await open();
    repo.loadFailure = const RendererFailure('superseded');
    await ctl().selectModel(ArModelCatalog.goatee);
    expect(read().loadErrorCode, isNull);
    expect(read().errors, isEmpty);
  });

  test('missing asset: reported as model_missing without calling native', () async {
    await open();
    loader = (_) async => throw Exception('no such asset');
    await ctl().selectModel(ArModelCatalog.goatee);
    expect(read().loadErrorCode, 'model_missing');
    expect(read().loading, isFalse);
    expect(read().loaded, isNull);
    expect(repo.loads, isEmpty);
    expect(read().errors.single, contains('model_missing'));
  });

  test('corrupt asset: reported as model_invalid and never reaches the native loader', () async {
    await open();
    loader = (_) async => Uint8List.fromList(List.generate(500, (i) => i % 251));
    await ctl().selectModel(ArModelCatalog.goatee);
    expect(read().loadErrorCode, 'model_invalid');
    expect(repo.loads, isEmpty);
    // A truncated REAL model is rejected the same way.
    final real = await readAssetFromDisk(ArModelCatalog.goatee.assetPath);
    loader = (_) async => Uint8List.sublistView(real, 0, real.length ~/ 3);
    await ctl().selectModel(ArModelCatalog.mustache);
    expect(read().loadErrorCode, 'model_invalid');
    expect(repo.loads, isEmpty);
  });

  test('a native load failure (GPU/resource) is shown with its code and recovers on the next selection', () async {
    await open();
    repo.loadFailure = const RendererFailure('model_load_failed', 'texture decode');
    await ctl().selectModel(ArModelCatalog.goatee);
    expect(read().loadErrorCode, 'model_load_failed');
    expect(read().loaded, isNull);
    repo.loadFailure = null;
    await ctl().selectModel(ArModelCatalog.mustache);
    expect(read().loadErrorCode, isNull);
    expect(read().loaded?.id, 'mustache');
  });

  test('visibility and the transform controls reach the renderer; transforms are real matrices', () async {
    await open();
    await ctl().setVisible(false);
    expect(read().modelVisible, isFalse);
    expect(repo.visibility.last, isFalse);
    await ctl().updateAdjust(const ModelAdjust(x: 0.1, yaw: 45, scale: 1.2, z: -0.6));
    final m = repo.transforms.last;
    expect(m.position, const ArVec3(0.1, 0, -0.6));
    expect(m.scale, closeTo(1.2, 1e-12));
    await ctl().resetAdjust();
    expect(repo.transforms.last, ModelAdjust.defaults.toTransform());
    await ctl().setRecenter(false);
    expect(repo.recenters.last, isFalse);
    await ctl().setMirrored(true);
    expect(repo.mirrors.last, isTrue);
  });

  test('head pose is only forwarded while following is on; the adjust becomes head-relative and returns to camera-relative', () async {
    await open();
    final frame = FaceTrackingFrame.fromMap(frameEvent());
    await ctl().feedHeadPose(HeadPoseInput.fromFrame(frame));
    expect(repo.poses, isEmpty, reason: 'not following: nothing is sent');

    await ctl().setFollowHeadPose(true);
    expect(read().adjust.z, 0, reason: 'head-relative, not 0.5 m in front of the camera');
    final input = HeadPoseInput.fromFrame(frame)!;
    await ctl().feedHeadPose(input);
    expect(repo.poses.last, same(input));
    expect(read().poseInputsSent, 1);
    await ctl().feedHeadPose(null); // face lost: the pose is cleared, not frozen
    expect(repo.poses.last, isNull);
    expect(read().poseInputsSent, 1);

    await ctl().setFollowHeadPose(false);
    expect(repo.poses.last, isNull);
    expect(read().adjust, ModelAdjust.defaults);
  });

  test('surface recreation: a second ready event restores every setting and reloads the model', () async {
    await open();
    await ctl().setMirrored(true);
    await ctl().setVisible(false);
    await ctl().setRecenter(false);
    await ctl().updateAdjust(const ModelAdjust(yaw: 30));
    await ctl().selectModel(ArModelCatalog.curlyTop);
    repo.mirrors.clear();
    repo.visibility.clear();
    repo.recenters.clear();
    repo.transforms.clear();
    repo.loads.clear();

    repo.pushReady(); // a fresh native renderer
    await pause();
    await pause();
    expect(repo.mirrors, [true]);
    expect(repo.visibility, [false]);
    expect(repo.recenters, [false]);
    expect(repo.transforms.single, const ModelAdjust(yaw: 30).toTransform());
    expect(repo.loads.single, (id: 'curly_top', recenter: false));
    expect(read().loaded?.id, 'curly_top');
  });

  test('a renderer that is not ready yet is not an error to show', () async {
    await open();
    repo.transformFailure = const RendererFailure('renderer_not_ready');
    await ctl().updateAdjust(const ModelAdjust(x: 0.2));
    expect(read().errors, isEmpty);
    repo.transformFailure = const RendererFailure('invalid_transform', 'bad');
    await ctl().updateAdjust(const ModelAdjust(x: 0.3));
    expect(read().errors.single, contains('invalid_transform'));
  });

  test('stats and native GPU/resource errors reach the state; the error list is bounded', () async {
    await open();
    repo.pushStats(const RendererStats(fps: 58.5, avgFrameMs: 2.4, maxFrameMs: 7, totalFrames: 300, nativeHeapMb: 180));
    repo.pushError(const RendererErrorEvent(code: 'renderer_error', fatal: false, detail: 'oops'));
    await pause();
    expect(read().stats.fps, 58.5);
    expect(read().errors.single, 'renderer_error: oops');
    for (var i = 0; i < 40; i++) {
      repo.pushError(RendererErrorEvent(code: 'e$i', fatal: i == 39));
    }
    await pause();
    expect(read().errors, hasLength(20));
    expect(read().errors.last, 'e39 (fatal)');
  });

  test('unloading clears the selection and tells the renderer', () async {
    await open();
    await ctl().selectModel(ArModelCatalog.goatee);
    await ctl().unloadModel();
    expect(read().selected, isNull);
    expect(read().loaded, isNull);
    expect(repo.unloadCalls, 1);
  });

  test('renderer disposal: leaving the screen cancels every native subscription and drops late results', () async {
    final sub = container.listen(arRendererControllerProvider, (_, _) {});
    await pause();
    repo.pushReady();
    await pause();
    expect(repo.hasReadyListener && repo.hasStatsListener && repo.hasErrorListener, isTrue);
    repo.loadGates = {'goatee': Completer<void>()};
    final pending = ctl().selectModel(ArModelCatalog.goatee);
    await pause();
    await pause();
    sub.close(); // the screen goes away: the auto-dispose provider is released
    await pause();
    expect(repo.hasReadyListener || repo.hasStatsListener || repo.hasErrorListener, isFalse);
    repo.loadGates['goatee']!.complete();
    await pending; // must complete quietly, without touching a disposed notifier
  });
}
