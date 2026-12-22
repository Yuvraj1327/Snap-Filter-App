import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/data/face_tracking_repository.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_camera_service.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/camera/ar/ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';

import '../face_tracking/fake_tracking_repository.dart';
import '../renderer/fake_ar_renderer_repository.dart';

ArFitProfiles realProfiles() => ArFitProfiles.parse((jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>());

void main() {
  group('fit.json and the catalogue', () {
    test('the bundled fit data parses and describes exactly the fifteen bundled models (10 hairstyles, 5 beards), one per bundled 2D filter', () {
      final p = realProfiles();
      expect(p.byId.keys, hasLength(15));
      expect(p.byId.values.where((m) => m.kind == ArFitKind.hair), hasLength(10));
      expect(p.byId.values.where((m) => m.kind == ArFitKind.beard), hasLength(5));
      expect(p.byId.keys, containsAll(['classic_short', 'short_boxed_beard']));
      expect(p['classic_short']!.kind, ArFitKind.hair);
      expect(p['short_boxed_beard']!.kind, ArFitKind.beard);
      expect(p['short_boxed_beard']!.jawMorph, 'jawOpen');
      expect(p['classic_short']!.jawMorph, isNull);
    });

    test('every asset named by fit.json exists, and the beard uses the DERIVED file (the original stays untouched)', () {
      final p = realProfiles();
      for (final profile in p.byId.values) {
        expect(File(profile.assetPath!).existsSync(), isTrue, reason: profile.assetPath);
      }
      expect(p['short_boxed_beard']!.assetPath, 'assets/models/derived/short_boxed_beard_jaw.glb');
      expect(File('assets/models/3d/short_boxed_beard.glb').existsSync(), isTrue);
      // The derived file carries the morph target (its glTF JSON names it); the original does not.
      bool hasJawTarget(String path) => latin1.decode(File(path).readAsBytesSync()).contains('"jawOpen"');
      expect(hasJawTarget('assets/models/derived/short_boxed_beard_jaw.glb'), isTrue);
      expect(hasJawTarget('assets/models/3d/short_boxed_beard.glb'), isFalse);
    });

    test('hair and beard land in different slots, so both can be on at once', () {
      final p = realProfiles();
      expect(p['classic_short']!.slot, 'hair');
      expect(p['short_boxed_beard']!.slot, 'beard');
    });

    test('a profile with a bad value is rejected, not half-applied', () {
      expect(() => ArFitProfiles.parse({'schema': 2, 'models': {}}), throwsFormatException);
      expect(
        () => ArFitProfile.fromJson('x', {'kind': 'hair', 'asset': 'http://evil/x.glb', 'offsetCm': [0, 0, 0]}),
        throwsFormatException,
      );
      expect(
        () => ArFitProfile.fromJson('x', {'kind': 'hair', 'asset': 'assets/models/3d/x.glb', 'offsetCm': [0, double.nan, 0]}),
        throwsFormatException,
      );
    });

    test('catalogue ids are namespaced so they can never be a 2D filter or a Snap Lens', () {
      expect(CustomArCatalog.all.map((s) => s.filterId), ['custom3d:classic_short', 'custom3d:short_boxed_beard']);
      expect(CustomArCatalog.byFilterId('custom3d:classic_short')!.kind, ArFitKind.hair);
      expect(CustomArCatalog.byFilterId('lens1'), isNull);
      expect(CustomArCatalog.byFilterId(null), isNull);
      final f = CustomArCatalog.shortBoxedBeard.toArFilter();
      expect(f.name, 'Short Boxed Beard');
      expect(f.categoryName, 'Beards');
      expect(CustomArCatalog.isCustom(f), isTrue);
      expect(CustomArCatalog.classicShort.kindLabel, '3D Hairstyle');
    });
  });

  group('CustomArEngine', () {
    late FakeArRendererRepository renderer;
    late CustomArEngine engine;
    final hair = CustomArCatalog.classicShort.toArFilter();
    final beard = CustomArCatalog.shortBoxedBeard.toArFilter();

    setUp(() {
      renderer = FakeArRendererRepository();
      engine = CustomArEngine(renderer: renderer, loadProfiles: () async => realProfiles());
    });
    tearDown(() => engine.dispose());

    test('is a camera-owning engine that composites its own photos and has no overlay-engine behaviour', () async {
      expect(engine, isA<CameraOwningArEngine>());
      expect(engine.capabilities.rendersFilters, isTrue);
      expect(engine.capabilities.compositesCapture, isTrue);
      expect(await engine.composeCapture('/tmp/a.jpg'), '/tmp/a.jpg');
    });

    test('a filter chosen before the surface exists waits, and is loaded when the renderer says ready', () async {
      await engine.initialize();
      await engine.applyFilter(hair);
      expect(renderer.fitted, isEmpty);
      expect(engine.active.keys, [ArFitKind.hair]);
      renderer.pushReady();
      await pumpEventQueue();
      expect(renderer.fitted.map((f) => f.id), ['classic_short']);
    });

    test('hair and beard load into separate slots and stay on together', () async {
      await engine.initialize();
      renderer.pushReady();
      await pumpEventQueue();
      await engine.applyFilter(hair);
      await engine.applyFilter(beard);
      expect(renderer.fitted.map((f) => f.slot), ['hair', 'beard']);
      expect(engine.active.keys, unorderedEquals([ArFitKind.hair, ArFitKind.beard]));
      expect(engine.primary!.id, beard.id, reason: 'the one chosen last');
    });

    test('tapping the filter that is on removes only that one', () async {
      await engine.initialize();
      renderer.pushReady();
      await pumpEventQueue();
      await engine.applyFilter(hair);
      await engine.applyFilter(beard);
      await engine.applyFilter(hair);
      expect(renderer.slotUnloads, ['hair']);
      expect(engine.active.keys, [ArFitKind.beard]);
      await engine.applyFilter(beard);
      expect(renderer.slotUnloads, ['hair', 'beard']);
      expect(engine.active, isEmpty);
      expect(engine.primary, isNull);
    });

    test('clearing removes both and supersedes a load still running', () async {
      renderer.fitGates['classic_short'] = Completer<void>();
      await engine.initialize();
      renderer.pushReady();
      await pumpEventQueue();
      final pending = engine.applyFilter(hair);
      await pumpEventQueue();
      await engine.applyFilter(null);
      expect(engine.active, isEmpty);
      expect(renderer.slotUnloads, [null]);
      renderer.fitGates['classic_short']!.complete();
      await pending;
      expect(engine.active, isEmpty);
    });

    test('a failed load takes the filter off again and reports it, once', () async {
      await engine.initialize();
      renderer.pushReady();
      await pumpEventQueue();
      renderer.loadFailure = const RendererFailure('invalid_model');
      final failures = <CustomArFailure>[];
      final sub = engine.failures.listen(failures.add);
      await engine.applyFilter(hair);
      await pumpEventQueue();
      expect(failures.map((f) => f.code), ['invalid_model']);
      expect(failures.single.filter.id, hair.id);
      expect(engine.active, isEmpty);
      await sub.cancel();
    });

    test('a load that was replaced ("superseded") is not an error', () async {
      await engine.initialize();
      renderer.pushReady();
      await pumpEventQueue();
      renderer.loadFailure = const RendererFailure('superseded');
      final failures = <CustomArFailure>[];
      final sub = engine.failures.listen(failures.add);
      await engine.applyFilter(hair);
      await pumpEventQueue();
      expect(failures, isEmpty);
      await sub.cancel();
    });

    test('when the surface is recreated (ready again) everything that is on is loaded again', () async {
      await engine.initialize();
      renderer.pushReady();
      await pumpEventQueue();
      await engine.applyFilter(hair);
      await engine.applyFilter(beard);
      renderer.fitted.clear();
      engine.onSurfaceGone();
      renderer.pushReady();
      await pumpEventQueue();
      expect(renderer.fitted.map((f) => f.id), unorderedEquals(['classic_short', 'short_boxed_beard']));
    });

    test('a filter that is not a custom 3D one is refused (it belongs to another engine)', () async {
      const other = ArFilter(id: 'lens1', name: 'Quiff', categoryId: 'g', categoryName: 'Snap Lenses');
      await expectLater(engine.applyFilter(other), throwsA(isA<ArEngineUnavailable>()));
      expect(renderer.fitted, isEmpty);
    });

    test('unreadable fit data is reported as "unavailable" and retried next time', () async {
      var calls = 0;
      final broken = CustomArEngine(
        renderer: renderer,
        loadProfiles: () async {
          calls++;
          if (calls == 1) throw const FormatException('bad');
          return realProfiles();
        },
      );
      addTearDown(broken.dispose);
      await expectLater(broken.initialize(), throwsA(isA<ArEngineUnavailable>()));
      await broken.initialize();
      expect(calls, 2);
    });

    test('debug numbers are switched on natively only when asked, and again after the surface returns', () async {
      await engine.initialize();
      await engine.setDebug(true); // not ready yet: remembered
      expect(renderer.debugCalls, isEmpty);
      renderer.pushReady();
      await pumpEventQueue();
      expect(renderer.debugCalls, [true]);
      await engine.setDebug(false);
      expect(renderer.debugCalls, [true, false]);
    });
  });

  group('CustomArCameraService', () {
    late FakeFaceTrackingRepository tracking;
    late FakeArRendererRepository renderer;
    late CustomArCameraService service;

    setUp(() {
      tracking = FakeFaceTrackingRepository();
      renderer = FakeArRendererRepository();
      service = CustomArCameraService(tracking: tracking, renderer: renderer);
    });

    test('opens the ONE native tracking camera in status-only mode and reports its setup', () async {
      final setup = await service.open(CameraFacing.front);
      expect(tracking.startCalls.single.front, isTrue);
      expect(tracking.startCalls.single.config.fullDetail, isFalse, reason: 'landmark arrays stay native in normal use');
      expect(setup.facing, CameraFacing.front);
      expect(setup.supportsFlash, isFalse);
      expect(setup.canSwitch, isTrue);
      await service.close();
      expect(tracking.stopCalls, 1);
    });

    test('the developer overlay turns full detail on, and a later open keeps it', () async {
      await service.setFullDetail(true);
      expect(tracking.detailCalls, [true]);
      await service.open(CameraFacing.back);
      expect(tracking.startCalls.single.config.fullDetail, isTrue);
    });

    test('availability needs both the tracker and the renderer', () async {
      expect(await service.isAvailable(), isTrue);
      tracking.availabilityResult = const FaceTrackingAvailability(false, 'unsupported_sdk');
      expect(await service.isAvailable(), isFalse);
      tracking.availabilityResult = const FaceTrackingAvailability(true);
      renderer.availabilityResult = const RendererAvailability(false, reason: 'no_gles3');
      expect(await service.isAvailable(), isFalse);
    });

    test('native failures become the camera failures the screen already knows', () async {
      tracking.startFailure = FaceTrackingFailure.fromCode('permission_denied');
      await expectLater(
        service.open(CameraFacing.front),
        throwsA(isA<CameraFailure>().having((e) => e.kind, 'kind', CameraFailureKind.permissionDenied)),
      );
      tracking.startFailure = FaceTrackingFailure.fromCode('no_camera');
      await expectLater(
        service.open(CameraFacing.front),
        throwsA(isA<CameraFailure>().having((e) => e.kind, 'kind', CameraFailureKind.noCamera)),
      );
      tracking.startFailure = FaceTrackingFailure.fromCode('session_busy');
      await expectLater(
        service.open(CameraFacing.front),
        throwsA(isA<CameraFailure>().having((e) => e.kind, 'kind', CameraFailureKind.unavailable)),
      );
    });

    test('capture is the natively composited photo (preview + 3D), never a raw frame', () async {
      expect(await service.capture(), '/tmp/composite.jpg');
      expect(renderer.composites, 1);
      renderer.compositeFailure = const RendererFailure('no_preview');
      await expectLater(service.capture(), throwsA(isA<CameraFailure>()));
    });

    test('no frames reach Dart and there is no flash', () async {
      await service.startFrames((_) {});
      await service.stopFrames();
      await expectLater(service.setFlash(CameraFlash.on), throwsA(isA<CameraFailure>()));
    });
  });
}
