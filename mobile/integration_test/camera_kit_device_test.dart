// On-device check of Snap Camera Kit: the real native session, the real Lens query against Snap's
// servers (staging token + Demo Lens Group from android/snap.properties), Lens apply/switch, camera
// flip, capture and lifecycle. Driven by test/integration/run_camera_kit_on_device.py, which grants
// the camera permission through the real system dialog. Prints DEVICE_REPORT lines.
//
// What this CANNOT check is how the Lens looks: open the saved photo (and watch the screen) to judge
// the rendering. A pass means the pipeline ran without errors, not that the effect is right.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/camera/data/camera_kit_bridge.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';
import 'package:snap_filter_app/features/filters/application/snap_lens_providers.dart';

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

  testWidgets('Snap Camera Kit: session, Lenses, apply, switch, flip, capture, lifecycle', (t) async {
    final availability = await MethodChannelCameraKitBridge().availability();
    report('availability=${availability.available} reason=${availability.reason}');
    expect(availability.available, isTrue,
        reason: 'Camera Kit is not available (${availability.reason}): check android/snap.properties and the device');

    await t.pumpWidget(ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(_config)],
      child: const MaterialApp(home: CameraScreen()),
    ));
    final container = ProviderScope.containerOf(t.element(find.byType(CameraScreen)));
    CameraState state() => container.read(cameraControllerProvider);

    await until(t, () => state().phase == CameraPhase.ready, seconds: 60, what: 'camera ready');
    expect(state().backend, CameraBackend.cameraKit, reason: 'Camera Kit should have been chosen');
    report('backend=${state().backend.name} facing=${state().facing.name} canSwitch=${state().canSwitch}');

    // The Lens list comes from Snap's servers: this proves the token and the Lens Group work.
    await t.tap(find.byTooltip('Filters'));
    await t.pump();
    await until(t, () => container.read(snapLensFilterListProvider).hasValue || container.read(snapLensFilterListProvider).hasError,
        seconds: 40, what: 'Lens list');
    final lenses = container.read(snapLensFilterListProvider);
    expect(lenses.hasError, isFalse, reason: 'Lens query failed: ${lenses.error}');
    final list = lenses.requireValue;
    report('lens_count=${list.length} names=${list.map((l) => l.name).join('|')}');
    expect(list, isNotEmpty, reason: 'the Lens Group returned no Lenses');
    await t.pumpAndSettle(const Duration(milliseconds: 300));

    // Lenses are loaded from Snap's servers and rendered on the GPU; on an emulator (software GL) one apply
    // can take 20+ s, on a phone it should take seconds. Each Lens gets 60 s. Apply Lenses until one works,
    // then switch to a second one: both must work for "apply" and "switch" to count as checked.
    final strip = find.descendant(of: find.byKey(const Key('filter-strip')), matching: find.byType(Scrollable));
    Future<void> showTile(Finder tile) async {
      await until(t, () => find.byKey(const Key('filter-strip')).evaluate().isNotEmpty, what: 'Lens strip');
      if (tile.evaluate().isNotEmpty) return;
      // The strip is a lazy horizontal list: scroll towards the tile, whichever side it is on.
      for (final dx in const [300.0, -300.0]) {
        try {
          await t.scrollUntilVisible(tile, dx, scrollable: strip, maxScrolls: 60);
          break;
        } on Object {
          // wrong direction: try the other one
        }
      }
      await t.pump();
    }

    Future<(bool, int)> tryLens(dynamic lens) async {
      final tile = find.byKey(Key('filter-${lens.id}'));
      await showTile(tile);
      final sw = Stopwatch()..start();
      await t.tap(tile);
      var ok = false;
      for (var i = 0; i < 300 && !ok; i++) {
        await t.pump(const Duration(milliseconds: 200));
        ok = state().activeFilter?.id == lens.id;
        if (!ok && state().loadingFilterId == null && i > 5) break; // the apply was answered: it failed
      }
      report('lens_try name=${lens.name} applied=$ok seconds=${(sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} '
          'notice=${state().notice?.kind.name}');
      if (ok) await t.pump(const Duration(seconds: 3)); // let it render a while
      return (ok, sw.elapsedMilliseconds);
    }

    final worked = <dynamic>[];
    for (final lens in list.take(8)) {
      if (worked.length == 2) break;
      if ((await tryLens(lens)).$1) worked.add(lens);
    }
    report('lenses_worked=${worked.map((l) => l.name).join('|')}');
    expect(worked, isNotEmpty, reason: 'no Lens could be applied');
    report(worked.length > 1 ? 'lens_switch=ok' : 'lens_switch=not_checked(only_one_lens_worked)');
    expect(state().activeFilter, isNotNull);
    final applied = list.firstWhere((l) => l.id == state().activeFilter!.id);

    // Photo with the Lens applied, saved to the gallery (MediaStore); the driver checks it with adb.
    await t.tap(find.bySemanticsLabel('Take photo'));
    await until(t, () => state().lastSavedName != null, what: 'photo saved to the gallery');
    report('capture_saved=ok name=${state().lastSavedName} lens=${state().activeFilter?.name}');

    // Flip the camera: the Lens stays selected.
    if (state().canSwitch) {
      await t.tap(find.byTooltip('Switch camera'));
      await until(t, () => state().phase == CameraPhase.ready && state().facing == CameraFacing.back, what: 'back camera');
      report('switch_to_back=ok lens_kept=${state().activeFilter?.name}');
      await t.pump(const Duration(seconds: 2));
      await t.tap(find.byTooltip('Switch camera'));
      await until(t, () => state().phase == CameraPhase.ready && state().facing == CameraFacing.front, what: 'front camera again');
      report('switch_to_front=ok');
    }

    // Clear the Lens.
    await showTile(find.byKey(const Key('filter-none')));
    await t.tap(find.byKey(const Key('filter-none')));
    await until(t, () => state().activeFilter == null, what: 'Lens cleared');
    report('lens_cleared=ok');

    // Background / foreground: Camera Kit is released, then comes back.
    final lensBefore = applied;
    await showTile(find.byKey(Key('filter-${lensBefore.id}')));
    await t.tap(find.byKey(Key('filter-${lensBefore.id}')));
    await until(t, () => state().activeFilter?.id == lensBefore.id, seconds: 90, what: 'Lens before pause');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await until(t, () => state().phase == CameraPhase.paused, what: 'paused');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await until(t, () => state().phase == CameraPhase.ready, what: 'resumed ready');
    expect(state().backend, CameraBackend.cameraKit, reason: 'must not fall back after a normal resume');
    report('lifecycle_background_foreground=ok lens_kept=${state().activeFilter?.name}');
    await t.pump(const Duration(seconds: 2));

    // Leaving the screen releases the camera and every Camera Kit resource.
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 1));
    report('dispose=ok');
  });
}
