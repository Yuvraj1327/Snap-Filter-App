import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/application/face_tracking_controller.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/data/face_tracking_repository.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/application/ar_renderer_controller.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_model_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_transform.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/presentation/ar_renderer_debug_screen.dart';

import '../face_tracking/fake_tracking_repository.dart';
import '../face_tracking/tracking_fixtures.dart';
import 'fake_ar_renderer_repository.dart';

/// Stream-cancel futures only complete in real time: let them run, then rebuild.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
  await tester.pump();
}

Future<void> pumpScreen(WidgetTester tester, FakeArRendererRepository renderer, FakeFaceTrackingRepository tracking, {bool ready = true}) async {
  tester.view.physicalSize = const Size(900, 2000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const ArRendererDebugScreen())]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      arRendererRepositoryProvider.overrideWithValue(renderer),
      assetBytesLoaderProvider.overrideWithValue(readAssetFromDisk),
      faceTrackingRepositoryProvider.overrideWithValue(tracking),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await settle(tester);
  if (ready) {
    renderer.pushReady();
    await settle(tester);
  }
}

Future<void> tapModel(WidgetTester tester, String id) async {
  final chip = find.byKey(Key('ar-model-$id'));
  await tester.ensureVisible(chip);
  await tester.pump();
  await tester.tap(chip);
}

void main() {
  testWidgets('shows all ten models, loads one on tap and displays the load time and what the GLB contains', (tester) async {
    final renderer = FakeArRendererRepository();
    await pumpScreen(tester, renderer, FakeFaceTrackingRepository());
    for (final m in ArModelCatalog.all) {
      expect(find.byKey(Key('ar-model-${m.id}')), findsOneWidget, reason: m.id);
    }
    await tapModel(tester, 'goatee');
    await settle(tester);
    expect(renderer.loads.single.id, 'goatee');
    expect(find.textContaining('load 120.0 ms'), findsOneWidget);
    expect(find.textContaining('model: Goatee'), findsOneWidget);
    expect(find.textContaining('BLEND'), findsWidgets);
    expect(find.textContaining('1024x1024'), findsOneWidget);
  });

  testWidgets('switching models loads each in turn; show/hide and transform sliders reach the renderer', (tester) async {
    final renderer = FakeArRendererRepository();
    await pumpScreen(tester, renderer, FakeFaceTrackingRepository());
    await tapModel(tester, 'classic_short');
    await settle(tester);
    await tapModel(tester, 'modern_quiff');
    await settle(tester);
    expect(renderer.loads.map((l) => l.id), ['classic_short', 'modern_quiff']);

    await tester.tap(find.byKey(const Key('ar-visible')));
    await tester.pump();
    expect(renderer.visibility.last, isFalse);

    final before = renderer.transforms.length;
    await tester.drag(find.byKey(const Key('ar-slider-yaw')), const Offset(80, 0));
    await tester.pump();
    expect(renderer.transforms.length, greaterThan(before));
    expect(renderer.transforms.last, isNot(ModelAdjust.defaults.toTransform()));

    await tester.tap(find.byKey(const Key('ar-reset')));
    await tester.pump();
    expect(renderer.transforms.last, ModelAdjust.defaults.toTransform());
  });

  testWidgets('a missing or corrupt model shows the error code and the GPU/resource error list', (tester) async {
    final renderer = FakeArRendererRepository();
    await pumpScreen(tester, renderer, FakeFaceTrackingRepository());
    renderer.loadFailure = const RendererFailure('model_load_failed');
    await tapModel(tester, 'full_beard');
    await settle(tester);
    expect(find.textContaining('LOAD ERROR: model_load_failed'), findsOneWidget);
    renderer.pushError(const RendererErrorEvent(code: 'renderer_error', fatal: false, detail: 'GL_OUT_OF_MEMORY'));
    await settle(tester);
    expect(find.textContaining('GL_OUT_OF_MEMORY'), findsOneWidget);
  });

  testWidgets('draw FPS and frame time from the render thread are shown', (tester) async {
    final renderer = FakeArRendererRepository();
    await pumpScreen(tester, renderer, FakeFaceTrackingRepository());
    renderer.pushStats(const RendererStats(fps: 59.9, avgFrameMs: 3.2, maxFrameMs: 9.1, totalFrames: 600, nativeHeapMb: 250));
    await settle(tester);
    expect(find.textContaining('draw 59.9 fps'), findsOneWidget);
    expect(find.textContaining('cpu 3.2 ms'), findsOneWidget);
  });

  testWidgets('unavailable device explains why instead of showing a blank screen', (tester) async {
    final renderer = FakeArRendererRepository()..availabilityResult = const RendererAvailability(false, reason: 'unsupported_gles');
    await pumpScreen(tester, renderer, FakeFaceTrackingRepository(), ready: false);
    expect(find.textContaining('unsupported_gles'), findsOneWidget);
  });

  testWidgets('camera mode uses the single phase-2 camera session; leaving camera mode stops it', (tester) async {
    final renderer = FakeArRendererRepository();
    final tracking = FakeFaceTrackingRepository();
    await pumpScreen(tester, renderer, tracking);
    expect(tracking.startCalls, isEmpty, reason: 'neutral mode opens no camera');
    await tester.tap(find.byKey(const Key('ar-camera-toggle')));
    await settle(tester);
    expect(tracking.startCalls, hasLength(1));
    await tester.tap(find.byKey(const Key('ar-camera-toggle')));
    await settle(tester);
    expect(tracking.stopCalls, greaterThanOrEqualTo(1));
    expect(tracking.startCalls, hasLength(1), reason: 'never a second camera session');
  });

  testWidgets('with the camera on, front-camera mirroring is forwarded and the real head pose only when "follow" is on', (tester) async {
    final renderer = FakeArRendererRepository();
    final tracking = FakeFaceTrackingRepository();
    await pumpScreen(tester, renderer, tracking);
    await tester.tap(find.byKey(const Key('ar-camera-toggle')));
    await settle(tester);

    tracking.pushEvent(const FaceTrackingEvent('ready', delegate: 'cpu'));
    tracking.pushFrame(FaceTrackingFrame.fromMap(frameEvent(mirrored: true)));
    await settle(tester);
    expect(renderer.mirrors.last, isTrue);
    expect(renderer.poses, isEmpty, reason: 'not following yet');

    await tester.tap(find.byKey(const Key('ar-follow-pose')));
    await settle(tester);
    tracking.pushFrame(FaceTrackingFrame.fromMap(frameEvent(mirrored: true, timestampMs: 2000)));
    await settle(tester);
    expect(renderer.poses.whereType<HeadPoseInput>().single.timestampMs, 2000);

    // Face lost: the pose is cleared instead of frozen on the last value.
    tracking.pushFrame(FaceTrackingFrame.fromMap(frameEvent(status: 'lost', faceFound: false, timestampMs: 3000)));
    await settle(tester);
    expect(renderer.poses.last, isNull);
  });

  testWidgets('background pauses drawing and releases the camera; foreground resumes both', (tester) async {
    final renderer = FakeArRendererRepository();
    final tracking = FakeFaceTrackingRepository();
    await pumpScreen(tester, renderer, tracking);
    await tester.tap(find.byKey(const Key('ar-camera-toggle')));
    await settle(tester);
    tracking.pushEvent(const FaceTrackingEvent('ready', delegate: 'cpu'));
    await settle(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await settle(tester);
    expect(renderer.actives, isEmpty, reason: 'inactive (a permission dialog) changes nothing');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settle(tester);
    expect(renderer.actives.first, isFalse);
    expect(tracking.stopCalls, greaterThanOrEqualTo(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(renderer.actives.last, isTrue);
    expect(tracking.startCalls, hasLength(2), reason: 'the camera restarts once, after the foreground');
  });

  testWidgets('leaving the screen cancels the renderer subscriptions', (tester) async {
    final renderer = FakeArRendererRepository();
    await pumpScreen(tester, renderer, FakeFaceTrackingRepository());
    expect(renderer.hasReadyListener, isTrue);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(renderer.hasReadyListener || renderer.hasStatsListener || renderer.hasErrorListener, isFalse);
  });
}
