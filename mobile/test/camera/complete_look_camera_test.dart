import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/application/custom_ar_providers.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_bundled.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_camera_service.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';
import 'package:snap_filter_app/features/filters/application/preview_image_providers.dart';
import 'package:snap_filter_app/features/filters/data/preview_image_store.dart';

import '../custom_ar/face_tracking/fake_tracking_repository.dart';
import '../custom_ar/prototype/custom_ar_prototype_test.dart' show realProfiles;
import '../custom_ar/renderer/fake_ar_renderer_repository.dart';
import '../support/fakes.dart';
import 'camera_fakes.dart';
import 'camera_kit_test.dart' show FakeCameraKitBridge;

/// "Preview Complete Look" in the live camera: the button, the sheet, and the three layers on one face. The native renderer is a fake
/// (no physical device here): this verifies what the app asks the renderer to do, not how it looks.
void main() {
  late FakeCameraService camera;
  late FakeFaceTrackingRepository tracking;
  late FakeArRendererRepository renderer;
  late InMemoryPreviewImageStore previews;

  final bundled = bundledSpecsFromFitJson((jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>());

  Future<void> pumpScreen(WidgetTester tester, {bool customAvailable = true}) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    if (!customAvailable) renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
    final rig = CameraTestRig(camera: camera, tracker: FakeFaceTracker(), engine: FakeRenderingEngine());
    final engine = CustomArEngine(
      renderer: renderer,
      loadProfiles: () async => realProfiles(),
      loadLibrary: () async => CustomArLibrary.merge(bundled: bundled, remote: const []),
    );
    final List<Override> overrides = [
      appConfigProvider.overrideWithValue(testConfig),
      ...rig.overrides,
      cameraKitBridgeProvider.overrideWithValue(FakeCameraKitBridge()),
      customArCameraServiceProvider.overrideWithValue(CustomArCameraService(tracking: tracking, renderer: renderer)),
      customArEngineProvider.overrideWithValue(engine),
      customArBundledProvider.overrideWith((ref) async => bundled),
      customArRemoteProvider.overrideWith((ref) async => const []),
      previewImageStoreProvider.overrideWithValue(previews),
    ];
    await tester.pumpWidget(ProviderScope(overrides: overrides, child: const MaterialApp(home: CameraScreen())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 20));
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('look-button')));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String id) async {
    final option = find.byKey(Key('look-option-custom3d:$id'));
    await tester.ensureVisible(option);
    await tester.pump();
    await tester.tap(option);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  setUp(() {
    camera = FakeCameraService();
    tracking = FakeFaceTrackingRepository();
    renderer = FakeArRendererRepository();
    previews = InMemoryPreviewImageStore();
  });

  testWidgets('the "Preview Complete Look" button is on the 3D camera, in the existing controls (shutter, gallery, filters stay)', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Preview Complete Look'), findsOneWidget);
    expect(find.bySemanticsLabel('Take photo'), findsOneWidget);
    expect(find.byTooltip('Gallery'), findsOneWidget);
    expect(find.byTooltip('Filters'), findsOneWidget);
  });

  testWidgets('there is no Complete Look button where the 3D engine cannot run (it cannot combine layers there)', (tester) async {
    await pumpScreen(tester, customAvailable: false);
    expect(find.text('Preview Complete Look'), findsNothing);
  });

  testWidgets('hairstyle + beard + moustache are chosen in the sheet and all three are fitted to the same face, without a camera restart', (tester) async {
    await pumpScreen(tester);
    expect(tracking.startCalls, hasLength(1));
    await openSheet(tester);
    await pick(tester, 'classic_short');
    await pick(tester, 'goatee');
    await pick(tester, 'mustache');
    expect(renderer.fitted.map((f) => f.slot), ['hair', 'beard', 'moustache']);
    expect(tracking.startCalls, hasLength(1), reason: 'one camera session, never reopened by a look change');
    expect(tester.widget<Text>(find.byKey(const Key('look-status-hair'))).data, 'Classic Short');
    expect(tester.widget<Text>(find.byKey(const Key('look-status-beard'))).data, 'Goatee');
    expect(tester.widget<Text>(find.byKey(const Key('look-status-moustache'))).data, 'Mustache');
  });

  testWidgets('a moustache is refused next to a beard that has one, and the user is told why', (tester) async {
    await pumpScreen(tester);
    await openSheet(tester);
    await pick(tester, 'full_beard');
    expect(tester.widget<Text>(find.byKey(const Key('look-status-moustache'))).data, 'Already included in Full Beard');
    await pick(tester, 'mustache'); // disabled in the sheet
    expect(renderer.fitted.map((f) => f.slot), ['beard']);
    // The same rule through the engine (Explore's Try On could ask for it): the user gets a message, nothing is drawn twice.
    final container = ProviderScope.containerOf(tester.element(find.byType(CameraScreen)));
    await container.read(cameraControllerProvider.notifier).selectFilter(bundled.firstWhere((s) => s.modelId == 'mustache').toArFilter());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Full Beard already has a moustache'), findsOneWidget);
    expect(renderer.fitted.map((f) => f.slot), ['beard']);
  });

  testWidgets('each layer can be removed on its own and Reset all clears the face', (tester) async {
    await pumpScreen(tester);
    await openSheet(tester);
    await pick(tester, 'classic_short');
    await pick(tester, 'goatee');
    await pick(tester, 'mustache');
    renderer.slotUnloads.clear();
    await tester.tap(find.byKey(const Key('look-remove-beard')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(renderer.slotUnloads, ['beard']);
    expect(find.byKey(const Key('look-remove-hair')), findsOneWidget, reason: 'the others stay');
    await tester.tap(find.byKey(const Key('look-reset')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(renderer.slotUnloads.last, isNull, reason: 'clears every slot');
    expect(tester.widget<Text>(find.byKey(const Key('look-status-hair'))).data, 'Nothing selected');
  });

  testWidgets('the filter strip has a Moustaches chip that lists only moustaches', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('custom-kind-moustache')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('filter-custom3d:mustache')), findsOneWidget);
    expect(find.byKey(const Key('filter-custom3d:classic_short')), findsNothing);
    expect(find.byKey(const Key('filter-custom3d:goatee')), findsNothing);
  });
}
