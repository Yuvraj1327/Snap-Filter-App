import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';

import '../support/fakes.dart';
import 'camera_fakes.dart';

void main() {
  late FakeCameraService camera;
  late FakeFaceTracker tracker;
  late CameraTestRig rig;

  Future<void> pumpScreen(
    WidgetTester tester, {
    AppConfig config = testConfig,
    FakeRenderingEngine? engine,
  }) async {
    rig = CameraTestRig(camera: camera, tracker: tracker, engine: engine);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        ...rig.overrides,
      ],
      child: const MaterialApp(home: CameraScreen()),
    ));
    await tester.pump(); // post-frame init
    await tester.pump(const Duration(milliseconds: 50));
  }

  setUp(() {
    camera = FakeCameraService();
    tracker = FakeFaceTracker();
  });

  testWidgets('shows a loading indicator while the camera starts, then the preview and controls',
      (tester) async {
    camera.openDelay = const Duration(milliseconds: 200);
    await pumpScreen(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byKey(const Key('fake-preview')), findsNothing);

    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('fake-preview')), findsOneWidget);
    expect(find.byTooltip('Filters'), findsOneWidget);
    expect(find.byTooltip('Switch camera'), findsOneWidget);
    expect(find.bySemanticsLabel('Take photo'), findsOneWidget);
    expect(find.byTooltip('Close camera'), findsOneWidget);
  });

  testWidgets('flash control is hidden on the front camera and appears on the back camera',
      (tester) async {
    await pumpScreen(tester);
    expect(find.byTooltip(RegExp('^Flash')), findsNothing);

    await tester.tap(find.byTooltip('Switch camera'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(camera.openedFacings, [CameraFacing.front, CameraFacing.back]);
    expect(find.byTooltip('Flash: off'), findsOneWidget);

    await tester.tap(find.byTooltip('Flash: off'));
    await tester.pump();
    expect(find.byTooltip('Flash: auto'), findsOneWidget);
    expect(camera.flashSet, [CameraFlash.auto]);
  });

  testWidgets('switch button is hidden when only one camera exists', (tester) async {
    camera.canSwitch = false;
    await pumpScreen(tester);
    expect(find.byTooltip('Switch camera'), findsNothing);
  });

  testWidgets('capture failure shows an error message', (tester) async {
    camera.captureFailure = const CameraFailure(CameraFailureKind.unavailable, 'The photo could not be taken. Try again.');
    await pumpScreen(tester);
    await tester.tap(find.bySemanticsLabel('Take photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('The photo could not be taken.'), findsOneWidget);
  });

  testWidgets('permission denied: explains, offers Allow and Open settings', (tester) async {
    camera.openFailure = const CameraFailure(CameraFailureKind.permissionDenied, 'Camera access was denied.');
    await pumpScreen(tester);
    expect(find.text('Camera access needed'), findsOneWidget);
    expect(find.text('Allow camera'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
    expect(find.byTooltip('Take photo'), findsNothing);

    // Granting and tapping Allow opens the camera.
    camera.openFailure = null;
    await tester.tap(find.text('Allow camera'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('fake-preview')), findsOneWidget);
  });

  testWidgets('restricted camera: no Allow button, settings only', (tester) async {
    camera.openFailure = const CameraFailure(CameraFailureKind.permissionRestricted, 'Restricted by policy.');
    await pumpScreen(tester);
    expect(find.text('Camera is restricted'), findsOneWidget);
    expect(find.text('Allow camera'), findsNothing);
    expect(find.text('Camera access is restricted on this device.'), findsOneWidget);
  });

  testWidgets('initialisation error: shows the reason and Try again recovers', (tester) async {
    camera.openFailure = const CameraFailure(CameraFailureKind.unavailable, 'The camera could not be started.');
    await pumpScreen(tester);
    expect(find.text('Camera unavailable'), findsOneWidget);
    camera.openFailure = null;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('fake-preview')), findsOneWidget);
  });

  testWidgets('no camera: clear message and no retry button', (tester) async {
    camera.openFailure = const CameraFailure(CameraFailureKind.noCamera, 'No camera was found on this device.');
    await pumpScreen(tester);
    expect(find.text('No camera found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  group('filter browser', () {
    Future<void> openBrowser(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
    }

    testWidgets('with no engine it says so, and an empty catalog says there are no filters', (tester) async {
      await pumpScreen(tester);
      await openBrowser(tester);
      expect(find.byKey(const Key('engine-notice')), findsOneWidget);
      expect(find.byKey(const Key('filters-empty')), findsOneWidget);
    });

    testWidgets('shows a loading indicator while the catalog loads', (tester) async {
      await pumpScreen(tester);
      rig.catalog.delay = const Duration(milliseconds: 200);
      rig.catalog.filterList = [testSummary('f1', 'Glasses')];
      await tester.tap(find.byTooltip('Filters'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('filters-loading')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('filter-f1')), findsOneWidget);
    });

    testWidgets('error state offers Try again, which reloads', (tester) async {
      await pumpScreen(tester);
      rig.catalog.filtersError = const AppException.network();
      await openBrowser(tester);
      expect(find.text('Filters could not be loaded.'), findsOneWidget);

      rig.catalog.filtersError = null;
      rig.catalog.filterList = [testSummary('f1', 'Glasses')];
      await tester.tap(find.byKey(const Key('filters-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-f1')), findsOneWidget);
    });

    testWidgets('lists categories horizontally and filters by the chosen one', (tester) async {
      await pumpScreen(tester);
      rig.catalog.categoryList = [testCategory('c1', 'Fun'), testCategory('c2', 'Beauty', order: 1)];
      rig.catalog.filterList = [
        testSummary('f1', 'Glasses', category: 'c1'),
        testSummary('f2', 'Glow', category: 'c2'),
      ];
      await openBrowser(tester);
      expect(find.byKey(const Key('category-all')), findsOneWidget);
      expect(find.byKey(const Key('category-c1')), findsOneWidget);
      expect(find.byKey(const Key('filter-f1')), findsOneWidget);
      expect(find.byKey(const Key('filter-f2')), findsOneWidget);

      await tester.tap(find.byKey(const Key('category-c2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-f1')), findsNothing);
      expect(find.byKey(const Key('filter-f2')), findsOneWidget);
      expect(rig.catalog.filterQueries.last, 'c2');
    });

    testWidgets('with the unconfigured engine, tapping a filter explains and does not download', (tester) async {
      await pumpScreen(tester);
      rig.catalog.filterList = [testSummary('f1', 'Test filter')];
      await openBrowser(tester);
      await tester.tap(find.byKey(const Key('filter-f1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('not set up'), findsWidgets);
      expect(rig.loader.requested, isEmpty);
      expect(camera.streaming, isFalse);
    });

    testWidgets('tapping a filter applies it live with a selection ring; None clears it', (tester) async {
      await pumpScreen(tester, engine: FakeRenderingEngine());
      rig.catalog.filterList = [testSummary('f1', 'Glasses'), testSummary('f2', 'Hat')];
      await openBrowser(tester);
      expect(find.byKey(const Key('engine-notice')), findsNothing);

      await tester.tap(find.byKey(const Key('filter-f1')));
      await tester.pumpAndSettle();
      var semantics = tester.getSemantics(find.byKey(const Key('filter-f1')));
      expect(semantics.flagsCollection.isSelected, isNotNull);
      expect(rig.loader.requested, ['f1']);

      await tester.tap(find.byKey(const Key('filter-f2')));
      await tester.pumpAndSettle();
      expect(rig.loader.requested, ['f1', 'f2']);
      expect(camera.openedFacings, hasLength(1), reason: 'switching must not restart the camera');

      await tester.tap(find.byKey(const Key('filter-none')));
      await tester.pumpAndSettle();
      expect(camera.liveCameras, 1);
    });

    testWidgets('a failed filter download shows a message and the browser stays usable', (tester) async {
      await pumpScreen(tester, engine: FakeRenderingEngine());
      rig.catalog.filterList = [testSummary('f1', 'Glasses')];
      rig.loader.failures['f1'] = const AppException.network();
      await openBrowser(tester);
      await tester.tap(find.byKey(const Key('filter-f1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not download'), findsOneWidget);
      expect(find.byKey(const Key('filter-f1')), findsOneWidget);
    });
  });

  group('capture feedback', () {
    testWidgets('a saved photo is confirmed', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.bySemanticsLabel('Take photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Saved to your photos.'), findsOneWidget);
      expect(rig.saver.saved, hasLength(1));
    });

    testWidgets('a denied gallery permission offers Settings', (tester) async {
      await pumpScreen(tester);
      rig.saver.failure =
          const PhotoFailure(PhotoFailureKind.permissionDenied, 'Allow photo access in Settings.');
      await tester.tap(find.bySemanticsLabel('Take photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Allow photo access in Settings to save pictures to your gallery.'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Saved to your photos.'), findsNothing);
    });

    testWidgets('a storage error is shown and nothing claims success', (tester) async {
      await pumpScreen(tester);
      rig.saver.failure = const PhotoFailure(PhotoFailureKind.storageFull, 'Not enough free storage to save the photo.');
      await tester.tap(find.bySemanticsLabel('Take photo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Not enough free storage'), findsOneWidget);
      expect(find.text('Saved to your photos.'), findsNothing);
    });
  });

  testWidgets('the face-sparkle "Face+" button is not in the customer camera (developer-only, behind FACE_TRACKING_DEBUG)', (tester) async {
    await pumpScreen(tester);
    // Neither the button nor its tooltip exists in a build made without --dart-define=FACE_TRACKING_DEBUG=true.
    expect(find.byTooltip('Show tracking debug'), findsNothing);
    expect(find.byIcon(Icons.face_retouching_natural), findsNothing);
    // The rest of the toolbar is untouched: switching cameras and the flash stay.
    expect(find.byTooltip('Switch camera'), findsOneWidget);
  });

  testWidgets('face status chip follows tracking when the developer overlay is on', (tester) async {
    await pumpScreen(tester);
    await ProviderScope.containerOf(tester.element(find.byType(CameraScreen))).read(cameraControllerProvider.notifier).setDebugOverlay(true);
    await tester.pump();
    expect(find.text('Looking for a face…'), findsOneWidget);

    tracker.showFaces(1);
    camera.emitFrame();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    expect(find.text('Face tracked'), findsOneWidget);
  });

  testWidgets('tracking debug toggle is not offered in production builds', (tester) async {
    const prod = AppConfig(
      environment: AppEnvironment.prod,
      apiBaseUrl: 'https://api.example',
      supabaseUrl: 'https://p.supabase.co',
      supabaseAnonKey: 'k',
      supportEmail: '',
      websiteUrl: '',
      instagramUrl: '',
    );
    await pumpScreen(tester, config: prod);
    expect(find.byTooltip('Show tracking debug'), findsNothing);
  });

  testWidgets('backgrounding releases the camera and foregrounding reopens it', (tester) async {
    await pumpScreen(tester);
    expect(camera.liveCameras, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(camera.liveCameras, 0);
    // Flutter stops drawing frames while backgrounded, so check the state rather
    // than the widget tree.
    expect(
      ProviderScope.containerOf(tester.element(find.byType(CameraScreen)))
          .read(cameraControllerProvider)
          .phase,
      CameraPhase.paused,
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(camera.liveCameras, 1);
    expect(find.byKey(const Key('fake-preview')), findsOneWidget);
  });

  testWidgets('a system dialog (inactive only) does not release the camera', (tester) async {
    await pumpScreen(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(milliseconds: 50));
    expect(camera.liveCameras, 1);
    expect(camera.closeCount, 1); // only the close() inside open()
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
    expect(camera.liveCameras, 1);
  });

  testWidgets('leaving the screen releases the camera', (tester) async {
    await pumpScreen(tester);
    expect(camera.liveCameras, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    expect(camera.liveCameras, 0);
  });
}
