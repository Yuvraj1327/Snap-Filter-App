// On-device check of the camera with the real `camera` plugin and real ML Kit.
// Driven by test/integration/run_camera_on_emulator.py (grants permission via the
// real system dialog). Prints DEVICE_REPORT lines the driver collects.
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';

const _config = AppConfig(
  environment: AppEnvironment.dev,
  apiBaseUrl: 'http://unused',
  supabaseUrl: '',
  supabaseAnonKey: '',
  supportEmail: '',
  websiteUrl: '',
  instagramUrl: '',
);

void report(String line) => debugPrint('DEVICE_REPORT $line');

Future<void> until(WidgetTester t, bool Function() ok, {int seconds = 30, String? what}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
    if (ok()) return;
  }
  fail('Timed out waiting for ${what ?? 'condition'}');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('real camera: preview, switch, capture, flash, tracking pipeline, lifecycle', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(_config)],
      child: const MaterialApp(home: CameraScreen()),
    ));
    final container = ProviderScope.containerOf(t.element(find.byType(CameraScreen)));
    CameraState state() => container.read(cameraControllerProvider);

    // Permission is granted through the real system dialog by the driver.
    await until(t, () => state().phase == CameraPhase.ready, seconds: 60, what: 'camera ready');
    await until(t, () => find.byType(CameraPreview).evaluate().isNotEmpty, what: 'CameraPreview widget');
    report('preview=ok facing=${state().facing.name} aspect=${state().previewAspectRatio.toStringAsFixed(3)} '
        'canSwitch=${state().canSwitch} flash=${state().supportsFlash}');
    expect(state().facing, CameraFacing.front);

    // Capture a real still and save it to the device gallery (MediaStore on
    // Android). The driver then confirms the file exists with adb.
    await t.tap(find.bySemanticsLabel('Take photo'));
    await until(t, () => state().lastSavedName != null, what: 'photo saved to the gallery');
    report('capture_saved=ok name=${state().lastSavedName}');
    expect(find.text('Saved to your photos.'), findsOneWidget);

    // Face-analysis pipeline on real frames (no real face is in front of the emulator).
    await t.tap(find.byTooltip('Show tracking debug'));
    await until(t, () => state().faceFrame.imageSize != Size.zero, what: 'first analysed frame');
    final size = state().faceFrame.imageSize;
    report('tracking_pipeline=ok analysedImage=${size.width.toInt()}x${size.height.toInt()} '
        'faces=${state().faceFrame.faces.length} status=${state().trackingStatus.name} '
        'mirrored=${state().faceFrame.mirrored}');
    expect(size.height, greaterThan(size.width), reason: 'upright portrait image expected');
    expect(state().faceFrame.mirrored, isTrue);

    // Throughput of the analysis loop (emulator CPU: indicative only).
    final sw = Stopwatch()..start();
    var frames = 0;
    var last = state().faceFrame;
    while (sw.elapsed < const Duration(seconds: 5)) {
      await t.pump(const Duration(milliseconds: 50));
      if (!identical(state().faceFrame, last)) {
        frames++;
        last = state().faceFrame;
      }
    }
    report('analysed_fps_emulator=${(frames / 5).toStringAsFixed(1)}');
    await t.tap(find.byTooltip('Hide tracking debug'));
    await until(t, () => !state().trackingActive, what: 'tracking stopped');

    // Switch to the back camera.
    if (state().canSwitch) {
      await t.tap(find.byTooltip('Switch camera'));
      await until(t, () => state().phase == CameraPhase.ready && state().facing == CameraFacing.back,
          what: 'back camera');
      await until(t, () => find.byType(CameraPreview).evaluate().isNotEmpty, what: 'back preview');
      report('switch_to_back=ok flash_supported=${state().supportsFlash}');
      if (state().supportsFlash) {
        await t.tap(find.byTooltip('Flash: off'));
        await t.pump(const Duration(milliseconds: 300));
        report('flash_mode=${state().flash.name}');
        expect(state().flash, CameraFlash.auto);
      }
      await t.tap(find.byTooltip('Switch camera'));
      await until(t, () => state().phase == CameraPhase.ready && state().facing == CameraFacing.front,
          what: 'front camera again');
      report('switch_to_front=ok');
    }

    // Background / foreground.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await until(t, () => state().phase == CameraPhase.paused, what: 'paused');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await until(t, () => state().phase == CameraPhase.ready, what: 'resumed ready');
    await until(t, () => find.byType(CameraPreview).evaluate().isNotEmpty, what: 'preview after resume');
    report('lifecycle_background_foreground=ok');

    // Leaving the screen releases the camera without errors.
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 1));
    report('dispose=ok');
  });
}
