import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/application/face_tracking_controller.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/data/face_tracking_repository.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/presentation/face_tracking_debug_screen.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/presentation/face_tracking_painter.dart';

import 'fake_tracking_repository.dart';
import 'tracking_fixtures.dart';

Future<void> pumpScreen(WidgetTester tester, FakeFaceTrackingRepository repo) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const FaceTrackingDebugScreen())]);
  await tester.pumpWidget(
    ProviderScope(overrides: [faceTrackingRepositoryProvider.overrideWithValue(repo)], child: MaterialApp.router(routerConfig: router)),
  );
  await settle(tester);
}

/// The controller's start/stop are chains of awaits that include stream-cancel futures, which only complete in real time
/// (not under the test's fake clock): let them run, then rebuild.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
  await tester.pump();
}

void main() {
  testWidgets('starts tracking on open, shows status and the pose of the current frame', (tester) async {
    final repo = FakeFaceTrackingRepository();
    await pumpScreen(tester, repo);
    expect(repo.startCalls, hasLength(1));
    expect(find.byKey(const Key('ft-panel')), findsOneWidget);

    repo.pushEvent(const FaceTrackingEvent('ready', delegate: 'cpu'));
    repo.pushFrame(FaceTrackingFrame.fromMap(frameEvent(
      raw: channelMap(landmarks: landmarkData(), matrix: yawMatrix(0), pose: poseMap(yaw: 12.5)),
      smoothed: channelMap(landmarks: landmarkData(), matrix: yawMatrix(0), pose: poseMap(yaw: 10)),
    )));
    await settle(tester);
    expect(find.textContaining('10.0'), findsWidgets, reason: 'smoothed view is the default');
    expect(find.byType(CustomPaint), findsWidgets);

    await tester.tap(find.byKey(const Key('ft-smoothed-view')));
    await tester.pump();
    expect(find.textContaining('12.5'), findsWidgets, reason: 'raw view shows the raw pose');
  });

  testWidgets('shows a clear message when permission is denied and when tracking is unavailable', (tester) async {
    final repo = FakeFaceTrackingRepository()..startFailure = FaceTrackingFailure.fromCode('permission_denied');
    await pumpScreen(tester, repo);
    expect(find.textContaining('permission'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('unavailable device explains why and offers no retry', (tester) async {
    final repo = FakeFaceTrackingRepository()..availabilityResult = const FaceTrackingAvailability(false, 'unsupported_sdk');
    await pumpScreen(tester, repo);
    expect(find.textContaining('unsupported_sdk'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
  });

  testWidgets('background releases the camera and foreground restarts it; inactive does nothing', (tester) async {
    final repo = FakeFaceTrackingRepository();
    await pumpScreen(tester, repo);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await settle(tester);
    expect(repo.stopCalls, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settle(tester);
    expect(repo.stopCalls, greaterThanOrEqualTo(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(repo.startCalls, hasLength(2), reason: 'resumed after a real background restarts tracking');
  });

  testWidgets('leaving the screen stops the native session', (tester) async {
    final repo = FakeFaceTrackingRepository();
    await pumpScreen(tester, repo);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(repo.stopCalls, greaterThanOrEqualTo(1));
  });

  test('painter repaints only when its inputs change and does not throw on partial data', () {
    final f = FaceTrackingFrame.fromMap(frameEvent());
    final p = FaceTrackingPainter(frame: f, channel: f.smoothed!);
    expect(p.shouldRepaint(FaceTrackingPainter(frame: f, channel: f.smoothed!)), isFalse);
    final g = FaceTrackingFrame.fromMap(frameEvent(timestampMs: 2000));
    expect(p.shouldRepaint(FaceTrackingPainter(frame: g, channel: g.smoothed!)), isTrue);
  });
}
