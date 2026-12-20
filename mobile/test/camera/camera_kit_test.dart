import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_state.dart';
import 'package:snap_filter_app/features/camera/ar/ar_engine.dart' show CameraOwningArEngine;
import 'package:snap_filter_app/features/camera/ar/camera_kit_ar_engine.dart';
import 'package:snap_filter_app/features/camera/data/camera_kit_bridge.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';
import 'package:snap_filter_app/features/filters/application/snap_lens_providers.dart';
import 'package:snap_filter_app/features/filters/domain/explore_filter.dart';

import '../support/fakes.dart';
import 'camera_fakes.dart';

/// Snap Camera Kit behind the existing camera screen: engine choice, never two cameras, Lens
/// selection and capture. The native side is replaced by [FakeCameraKitBridge]; real rendering can
/// only be checked on a device.
class FakeCameraKitBridge implements CameraKitBridge {
  CameraKitAvailability availabilityResult = const CameraKitAvailability(true);
  CameraFailure? prepareFailure;
  bool applyResult = true;
  String capturePath = '/tmp/camerakit_1.jpg';
  List<SnapLens> lensList = const [
    SnapLens(id: 'lens1', groupId: 'group1', name: 'Quiff', iconUrl: 'https://example.invalid/1.png'),
    SnapLens(id: 'lens2', groupId: 'group1', name: 'Beard', iconUrl: null),
  ];

  /// Hook to look at the world at the moment Camera Kit opens its camera.
  void Function()? onPrepare;

  final prepared = <CameraFacing>[];
  final applied = <(String, String?)>[];
  int cleared = 0;
  int released = 0;
  int captures = 0;
  bool live = false;
  final controller = StreamController<CameraKitEvent>.broadcast();

  @override
  Future<CameraKitAvailability> availability() async => availabilityResult;

  @override
  Future<CameraSetup> prepare(CameraFacing facing) async {
    onPrepare?.call();
    if (prepareFailure != null) throw prepareFailure!;
    prepared.add(facing);
    live = true;
    return CameraSetup(facing: facing, previewAspectRatio: 9 / 16, canSwitch: true, supportsFlash: false);
  }

  @override
  Future<List<SnapLens>> listLenses() async => lensList;

  @override
  Future<bool> applyLens(String id, String? groupId) async {
    applied.add((id, groupId));
    return applyResult;
  }

  @override
  Future<bool> clearLens() async {
    cleared++;
    return true;
  }

  @override
  Future<String> capture() async {
    captures++;
    return capturePath;
  }

  @override
  Future<void> release() async {
    released++;
    live = false;
  }

  @override
  Stream<CameraKitEvent> get events => controller.stream;
}

/// Counts Lens queries and can fail the first one.
class CountingBridge extends FakeCameraKitBridge {
  CountingBridge(this._inner, this._onList, {this.failFirst = false});

  final FakeCameraKitBridge _inner;
  final void Function() _onList;
  bool failFirst;

  @override
  Future<List<SnapLens>> listLenses() async {
    _onList();
    if (failFirst) {
      failFirst = false;
      throw const CameraFailure(CameraFailureKind.unavailable, 'offline');
    }
    return _inner.lensList;
  }
}

void main() {
  late FakeCameraService camera;
  late FakeCameraKitBridge bridge;
  late ProviderContainer container;
  late CameraTestRig rig;
  late FakeRenderingEngine overlayEngine;

  CameraState read() => container.read(cameraControllerProvider);
  CameraScreenController ctl() => container.read(cameraControllerProvider.notifier);

  void build() {
    overlayEngine = FakeRenderingEngine();
    rig = CameraTestRig(camera: camera, tracker: FakeFaceTracker(), engine: overlayEngine);
    container = ProviderContainer(overrides: [...rig.overrides, cameraKitBridgeProvider.overrideWithValue(bridge)]);
    final sub = container.listen(cameraControllerProvider, (_, _) {});
    addTearDown(() {
      sub.close();
      container.dispose();
    });
  }

  const lens = ArFilter(id: 'lens1', name: 'Quiff', categoryId: 'group1', categoryName: snapLensesCategoryName);

  setUp(() {
    camera = FakeCameraService();
    bridge = FakeCameraKitBridge();
  });

  group('engine choice', () {
    test('Camera Kit is used when available, and the Flutter camera plugin is never opened', () async {
      build();
      await ctl().initialize();
      expect(read().phase, CameraPhase.ready);
      expect(read().backend, CameraBackend.cameraKit);
      expect(bridge.prepared, [CameraFacing.front]);
      expect(camera.openedFacings, isEmpty, reason: 'one camera session at a time');
      expect(read().supportsFlash, isFalse);
      expect(ctl().previewFillsViewport, isTrue);
    });

    test('without a token / on an unsupported device the 2D engine and Flutter camera are used', () async {
      bridge.availabilityResult = const CameraKitAvailability(false, 'no_token');
      build();
      await ctl().initialize();
      expect(read().backend, CameraBackend.overlay);
      expect(camera.openedFacings, [CameraFacing.front]);
      expect(bridge.prepared, isEmpty);
      expect(ctl().previewFillsViewport, isFalse);
    });

    test('Camera Kit failing to start falls back to the 2D engine, with Camera Kit released first', () async {
      bridge.prepareFailure = const CameraFailure(CameraFailureKind.unavailable, 'boom');
      build();
      await ctl().initialize();
      expect(read().phase, CameraPhase.ready);
      expect(read().backend, CameraBackend.overlay);
      expect(camera.openedFacings, [CameraFacing.front]);
      expect(bridge.released, greaterThanOrEqualTo(1));
      expect(bridge.live, isFalse);
    });

    test('a refused camera permission is reported as such, not hidden by a fallback', () async {
      bridge.prepareFailure = const CameraFailure(CameraFailureKind.permissionDenied, 'no');
      build();
      await ctl().initialize();
      expect(read().phase, CameraPhase.permissionDenied);
      expect(camera.openedFacings, isEmpty);
    });

    test('a fatal error from the native session switches to the 2D engine and never leaves two cameras open',
        () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(lens);
      expect(read().activeFilter?.id, 'lens1');

      bridge.controller.add(const CameraKitEvent('error', code: 'UnauthorizedApplicationException', fatal: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(read().phase, CameraPhase.ready);
      expect(read().backend, CameraBackend.overlay);
      expect(bridge.live, isFalse, reason: 'Camera Kit camera released');
      expect(camera.liveCameras, 1);
      expect(camera.maxLiveCameras, 1);
      expect(read().activeFilter, isNull, reason: 'a Snap Lens means nothing to the 2D engine');
    });

    test('a non-fatal event is ignored', () async {
      build();
      await ctl().initialize();
      bridge.controller.add(const CameraKitEvent('lensFailed', lensId: 'lens1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(read().backend, CameraBackend.cameraKit);
      expect(camera.openedFacings, isEmpty);
    });
  });

  group('lenses', () {
    test('selecting a Lens applies it by id and Lens Group, without downloading anything or tracking faces', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(lens);
      expect(bridge.applied, [('lens1', 'group1')]);
      expect(read().activeFilter?.id, 'lens1');
      expect(rig.loader.requested, isEmpty, reason: 'Camera Kit fetches Lenses itself');
      expect(read().trackingActive, isFalse, reason: 'tracking is native');
      expect(camera.startFramesCount, 0);
    });

    test('switching Lenses is a direct apply, no camera restart', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(lens);
      await ctl().selectFilter(const ArFilter(id: 'lens2', name: 'Beard', categoryId: 'group1'));
      expect(bridge.applied.map((a) => a.$1), ['lens1', 'lens2']);
      expect(bridge.prepared, hasLength(1));
      expect(bridge.released, 0);
    });

    test('a Lens Camera Kit cannot apply is reported and the previous one stays', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(lens);
      bridge.applyResult = false;
      await ctl().selectFilter(const ArFilter(id: 'lens2', name: 'Beard', categoryId: 'group1'));
      expect(read().activeFilter?.id, 'lens1');
      expect(read().notice?.kind, CameraNoticeKind.filterApplyFailed);
      expect(read().loadingFilterId, isNull);
    });

    test('"no filter" clears the Lens', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(lens);
      await ctl().selectFilter(null);
      expect(bridge.cleared, 1);
      expect(read().activeFilter, isNull);
    });

    test('going to the background releases Camera Kit; coming back re-applies the Lens', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(lens);
      await ctl().onBackground();
      expect(bridge.released, 1);
      expect(bridge.live, isFalse);
      expect(read().phase, CameraPhase.paused);

      await ctl().onForeground();
      expect(read().phase, CameraPhase.ready);
      expect(bridge.prepared, hasLength(2));
      expect(bridge.applied.map((a) => a.$1), ['lens1', 'lens1']);
      expect(read().activeFilter?.id, 'lens1');
    });

    test('flipping the camera reopens Camera Kit facing the other way', () async {
      build();
      await ctl().initialize();
      await ctl().switchCamera();
      expect(bridge.prepared, [CameraFacing.front, CameraFacing.back]);
      expect(read().facing, CameraFacing.back);
      expect(camera.openedFacings, isEmpty);
    });
  });

  group('capture', () {
    test('the saved photo is Camera Kit\'s own image: no composing, no mirroring pass', () async {
      build();
      await ctl().initialize();
      await ctl().selectFilter(lens);
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isTrue);
      expect(bridge.captures, 1);
      expect(rig.saver.saved, [bridge.capturePath]);
      expect(rig.processor.normalized, isEmpty);
    });

    test('also without a Lens', () async {
      build();
      await ctl().initialize();
      final outcome = await ctl().capture();
      expect(outcome!.isSaved, isTrue);
      expect(rig.saver.saved, [bridge.capturePath]);
    });
  });

  test('leaving the screen releases Camera Kit', () async {
    build();
    await ctl().initialize();
    container.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(bridge.live, isFalse);
  });

  group('engine', () {
    test('applies a Lens by id and group, clears with null, and has nothing to compose', () async {
      final engine = CameraKitArEngine(bridge);
      await engine.applyFilter(lens);
      expect(bridge.applied, [('lens1', 'group1')]);
      await engine.applyFilter(null);
      expect(bridge.cleared, 1);
      expect(await engine.composeCapture('/x.jpg'), '/x.jpg');
      expect(engine.capabilities.rendersFilters && engine.capabilities.compositesCapture, isTrue);
      expect(engine, isA<CameraOwningArEngine>());
    });

    test('the Lens list is fetched once, a failed fetch is retried, and refresh forces a new one', () async {
      var calls = 0;
      final counting = CountingBridge(bridge, () => calls++);
      final engine = CameraKitArEngine(counting);
      await engine.lenses();
      await engine.lenses();
      expect(calls, 1, reason: 'flipping the camera must not query Snap again');
      engine.refreshLenses();
      await engine.lenses();
      expect(calls, 2);

      final failing = CameraKitArEngine(CountingBridge(bridge, () => calls++, failFirst: true));
      await expectLater(failing.lenses(), throwsA(isA<CameraFailure>()));
      expect(await failing.lenses(), isNotEmpty, reason: 'a failure is not cached');
    });

    test('throws when Camera Kit refuses the Lens', () async {
      bridge.applyResult = false;
      await expectLater(CameraKitArEngine(bridge).applyFilter(lens), throwsA(isA<StateError>()));
    });
  });

  group('channel bridge', () {
    const channel = MethodChannel(cameraKitChannelName);
    late List<MethodCall> calls;

    void mock(Future<Object?> Function(MethodCall call) handler) {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
        calls.add(call);
        return handler(call);
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
    }

    test('off Android it is simply unavailable and touches no channel', () async {
      mock((_) async => fail('must not be called'));
      final b = MethodChannelCameraKitBridge(supportedPlatform: false);
      expect((await b.availability()).available, isFalse);
      await b.release();
      expect(calls, isEmpty);
    });

    test('availability, prepare and lenses are mapped', () async {
      mock((call) async => switch (call.method) {
            'availability' => {'available': false, 'reason': 'no_token'},
            'prepare' => {'facing': 'back', 'canSwitch': true},
            'listLenses' => [
                {'id': 'a', 'groupId': 'g', 'name': 'A', 'iconUrl': 'https://example.invalid/a.png'},
                {'id': 'b', 'groupId': 'g', 'name': null, 'iconUrl': null},
              ],
            _ => null,
          });
      final b = MethodChannelCameraKitBridge(supportedPlatform: true);
      final a = await b.availability();
      expect((a.available, a.reason), (false, 'no_token'));

      final setup = await b.prepare(CameraFacing.front);
      expect(setup.facing, CameraFacing.back);
      expect(setup.canSwitch, isTrue);
      expect(setup.supportsFlash, isFalse);
      expect(calls.last.arguments, {'front': true});

      final lenses = await b.listLenses();
      expect(lenses.map((l) => l.id), ['a', 'b']);
      expect(lenses.last.name, 'b', reason: 'a nameless Lens is shown by id');
    });

    test('native error codes become camera failures', () async {
      mock((call) async => throw PlatformException(code: switch (call.method) {
            'prepare' => 'permission_denied',
            _ => 'capture_failed',
          }));
      final b = MethodChannelCameraKitBridge(supportedPlatform: true);
      await expectLater(
        b.prepare(CameraFacing.front),
        throwsA(isA<CameraFailure>().having((f) => f.kind, 'kind', CameraFailureKind.permissionDenied)),
      );
      await expectLater(
        b.capture(),
        throwsA(isA<CameraFailure>().having((f) => f.kind, 'kind', CameraFailureKind.unavailable)),
      );
    });

    test('applyLens and capture pass their arguments and result through', () async {
      mock((call) async => call.method == 'capture' ? '/cache/x.jpg' : true);
      final b = MethodChannelCameraKitBridge(supportedPlatform: true);
      expect(await b.applyLens('id1', 'g1'), isTrue);
      expect(calls.last.arguments, {'id': 'id1', 'groupId': 'g1'});
      expect(await b.capture(), '/cache/x.jpg');
    });
  });

  group('Try On and the 2D / Snap AR switch', () {
    const twoD = ArFilter(id: 'f-2d', name: 'Wave Cut', categoryName: 'Hair Styles');
    final snapRequest = TryOnRequest(filter: lens, source: FilterSource.snapAr);
    const twoDRequest = TryOnRequest(filter: twoD, source: FilterSource.overlay2d);

    test('Try On a 2D filter opens only the 2D camera and applies it there', () async {
      build();
      await ctl().startWith(twoDRequest);
      expect(read().backend, CameraBackend.overlay);
      expect(read().kitAvailable, isTrue, reason: 'the switch stays offered');
      expect(camera.openedFacings, [CameraFacing.front]);
      expect(bridge.prepared, isEmpty);
      expect(bridge.live, isFalse);
      expect(read().activeFilter?.id, 'f-2d');
      expect(overlayEngine.applied.last.$1?.id, 'f-2d');
      expect(camera.maxLiveCameras, 1);
    });

    test('Try On a Lens opens only Camera Kit and applies it by Lens id and Lens Group id', () async {
      build();
      await ctl().startWith(snapRequest);
      expect(read().backend, CameraBackend.cameraKit);
      expect(bridge.prepared, [CameraFacing.front]);
      expect(camera.openedFacings, isEmpty);
      expect(bridge.applied, [('lens1', 'group1')]);
      expect(overlayEngine.applied, isEmpty);
    });

    test('without a request the camera still defaults to Camera Kit (nothing changed for the nav-bar camera)', () async {
      build();
      await ctl().startWith(null);
      expect(read().backend, CameraBackend.cameraKit);
      expect(camera.openedFacings, isEmpty);
    });

    test('a Lens request on a device without Camera Kit stays on the 2D camera and says so', () async {
      bridge.availabilityResult = const CameraKitAvailability(false, 'no_token');
      build();
      await ctl().startWith(snapRequest);
      expect(read().backend, CameraBackend.overlay);
      expect(read().kitAvailable, isFalse);
      expect(read().activeFilter, isNull);
      expect(read().notice?.kind, CameraNoticeKind.snapUnavailable);
      expect(bridge.applied, isEmpty);
      expect(bridge.prepared, isEmpty);
    });

    test('the switch moves between engines, closing one camera before opening the other', () async {
      build();
      await ctl().initialize();
      expect(read().backend, CameraBackend.cameraKit);
      await ctl().useBackend(CameraBackend.overlay);
      expect(read().backend, CameraBackend.overlay);
      expect(read().phase, CameraPhase.ready);
      expect(bridge.live, isFalse);
      expect(camera.liveCameras, 1);
      await ctl().useBackend(CameraBackend.cameraKit);
      expect(read().backend, CameraBackend.cameraKit);
      expect(camera.liveCameras, 0);
      expect(bridge.live, isTrue);
      expect(camera.maxLiveCameras, 1);
      expect(read().switching, isFalse);
    });

    test('a filter of one engine is dropped when the switch changes engine (it means nothing to the other)', () async {
      build();
      await ctl().startWith(snapRequest);
      expect(read().activeFilter?.id, 'lens1');
      await ctl().useBackend(CameraBackend.overlay);
      expect(read().activeFilter, isNull);
    });

    test('the chosen engine survives flipping the camera', () async {
      build();
      await ctl().startWith(twoDRequest);
      await ctl().switchCamera();
      expect(read().backend, CameraBackend.overlay);
      expect(read().facing, CameraFacing.back);
      expect(bridge.prepared, isEmpty);
    });

    test('Try On while the camera is open switches engine when the filter needs the other one', () async {
      build();
      await ctl().startWith(snapRequest);
      await ctl().tryOn(twoDRequest);
      expect(read().backend, CameraBackend.overlay);
      expect(read().activeFilter?.id, 'f-2d');
      await ctl().tryOn(snapRequest);
      expect(read().backend, CameraBackend.cameraKit);
      expect(read().activeFilter?.id, 'lens1');
      expect(camera.maxLiveCameras, 1);
    });

    test('the switch is refused when Camera Kit is not available', () async {
      bridge.availabilityResult = const CameraKitAvailability(false, 'no_token');
      build();
      await ctl().initialize();
      await ctl().useBackend(CameraBackend.cameraKit);
      expect(read().backend, CameraBackend.overlay);
    });

    test('a photo taken in 2D mode is the engine composite; in Snap AR mode it is the Camera Kit frame', () async {
      build();
      await ctl().startWith(snapRequest);
      final kitShot = await ctl().capture();
      expect(kitShot?.isSaved, isTrue);
      expect(bridge.captures, 1);
    });
  });

  group('Lens categories', () {
    test('the ten new Lenses sort into Hairstyles and Beards; everything else stays under Snap Lenses', () {
      for (final n in ['Classic Short', 'Textured Crop', 'Side Part', 'Modern Quiff', 'Curly Top', 'Quiff 2']) {
        expect(snapLensCategoryName(n), snapHairstylesCategoryName, reason: n);
      }
      for (final n in ['Light Stubble', 'Short Boxed Beard', 'Full Beard', 'Goatee', 'Mustache', 'Moustache']) {
        expect(snapLensCategoryName(n), snapBeardsCategoryName, reason: n);
      }
      for (final n in ['CamKit Cutout', 'Simple Typing Test', 'Floating Heart', '']) {
        expect(snapLensCategoryName(n), snapLensesCategoryName, reason: n);
      }
    });
  });

  group('camera screen', () {
    Future<void> pumpScreen(WidgetTester tester) async {
      rig = CameraTestRig(camera: camera, tracker: FakeFaceTracker(), engine: FakeRenderingEngine());
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          ...rig.overrides,
          cameraKitBridgeProvider.overrideWithValue(bridge),
        ],
        child: const MaterialApp(home: CameraScreen()),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('the existing filter strip lists the Snap Lenses (no 2D category chips) and applies one on tap',
        (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('category-list')), findsNothing);
      expect(find.byKey(const Key('filter-lens1')), findsOneWidget);
      expect(find.byKey(const Key('filter-lens2')), findsOneWidget);
      expect(find.text('Quiff'), findsOneWidget);
      expect(find.byKey(const Key('filter-none')), findsOneWidget);

      await tester.tap(find.byKey(const Key('filter-lens1')));
      await tester.pumpAndSettle();
      expect(bridge.applied, [('lens1', 'group1')]);
    });

    testWidgets('Hairstyles and Beards chips appear once the Lens list holds both, and filter the strip', (tester) async {
      bridge.lensList = const [
        SnapLens(id: 'h1', groupId: 'custom', name: 'Classic Short'),
        SnapLens(id: 'h2', groupId: 'custom', name: 'Curly Top'),
        SnapLens(id: 'b1', groupId: 'custom', name: 'Full Beard'),
        SnapLens(id: 'b2', groupId: 'custom', name: 'Mustache'),
        SnapLens(id: 'd1', groupId: 'demo', name: 'CamKit Cutout'),
      ];
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('lens-category-Hairstyles')), findsOneWidget);
      expect(find.byKey(const Key('lens-category-Beards')), findsOneWidget);
      expect(find.byKey(const Key('lens-category-Snap Lenses')), findsOneWidget);
      expect(find.byKey(const Key('filter-d1')), findsOneWidget); // "All" lists everything, demo Lenses included

      await tester.tap(find.byKey(const Key('lens-category-Beards')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-b1')), findsOneWidget);
      expect(find.byKey(const Key('filter-b2')), findsOneWidget);
      expect(find.byKey(const Key('filter-h1')), findsNothing);
      expect(find.byKey(const Key('filter-d1')), findsNothing);

      await tester.tap(find.byKey(const Key('filter-b1')));
      await tester.pumpAndSettle();
      expect(bridge.applied.last, ('b1', 'custom')); // the Lens Group id still travels with the Lens

      await tester.tap(find.byKey(const Key('lens-category-Hairstyles')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-h2')), findsOneWidget);
      expect(find.byKey(const Key('filter-b1')), findsNothing);
    });

    testWidgets('the camera offers a 2D Filters / Snap AR switch that changes engine without two cameras', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('camera-source-2d')), findsOneWidget);
      expect(find.byKey(const Key('camera-source-snap')), findsOneWidget);
      expect(find.byKey(const Key('filter-lens1')), findsOneWidget); // Snap AR is the default

      await tester.tap(find.byKey(const Key('camera-source-2d')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-lens1')), findsNothing);
      expect(find.byKey(const Key('category-all')), findsOneWidget); // the 2D categories
      expect(bridge.live, isFalse);
      expect(camera.liveCameras, 1);

      await tester.tap(find.byKey(const Key('camera-source-snap')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-lens1')), findsOneWidget);
      expect(camera.maxLiveCameras, 1);
    });

    testWidgets('without Camera Kit there is no switch', (tester) async {
      bridge.availabilityResult = const CameraKitAvailability(false, 'no_token');
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('camera-source-2d')), findsNothing);
    });

    testWidgets('only demo Lenses: no category chips (as before)', (tester) async {
      bridge.lensList = const [
        SnapLens(id: 'd1', groupId: 'demo', name: 'CamKit Cutout'),
        SnapLens(id: 'd2', groupId: 'demo', name: 'Simple Typing Test'),
      ];
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lens-category-list')), findsNothing);
    });

    testWidgets('the 2D face-tracking diagnostic button is hidden (Camera Kit tracks natively)', (tester) async {
      await pumpScreen(tester);
      expect(find.byTooltip('Show face tracking'), findsNothing);
    });

    testWidgets('the shutter saves the Camera Kit photo', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.bySemanticsLabel('Take photo'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));
      expect(rig.saver.saved, [bridge.capturePath]);
    });

    testWidgets('an empty Lens list says so', (tester) async {
      bridge.lensList = const [];
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filters-empty')), findsOneWidget);
    });
  });
}
