import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_model_store.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/models/filter_models.dart';

import '../renderer/fake_ar_renderer_repository.dart';
import 'custom_ar_prototype_test.dart' show realProfiles;

CustomArFilterSpec remote(String id, String kind, {String? sha}) => CustomArFilterSpec.fromSummary(FilterSummary.fromJson({
      'id': id,
      'name': 'Remote $id',
      'category_id': 'c',
      'category_name': kind == 'hair' ? 'Hairstyles' : 'Beards',
      'thumbnail_url': null,
      'sort_order': 0,
      'updated_at': null,
      'provider': 'custom_3d',
      'kind': kind,
      'model': {
        'sha256': sha ?? ('c' * 63 + (kind == 'hair' ? 'd' : 'e')),
        'bytes': 1000,
        'fit': {
          'kind': kind,
          'offsetCm': kind == 'hair' ? [0.0, 2.7, -4.2] : [0.0, 2.45, -3.9],
          'modelScale': 0.97,
          'adaptChin': kind == 'beard',
          if (kind == 'beard') 'jawMorph': 'jawOpen',
          'occluders': [
            {'centerM': [0, 0, 0], 'radiiM': [0.078, 0.115, 0.095], 'minYM': -0.02, 'scale': 0.985},
          ],
        },
      },
    }))!;

void main() {
  late FakeArRendererRepository renderer;
  late CustomArEngine engine;
  late List<String> resolved;
  late Directory dir;
  Object? resolveFailure;
  Completer<void>? gate;
  late CustomArLibrary library;

  setUp(() {
    renderer = FakeArRendererRepository();
    resolved = [];
    resolveFailure = null;
    gate = null;
    dir = Directory.systemTemp.createTempSync('remote_engine_test');
    library = CustomArLibrary.merge(bundled: CustomArCatalog.all, remote: [remote('r-hair', 'hair'), remote('r-hair2', 'hair'), remote('r-beard', 'beard')]);
    engine = CustomArEngine(
      renderer: renderer,
      loadProfiles: () async => realProfiles(),
      loadLibrary: () async => library,
      resolveModel: (spec) async {
        resolved.add(spec.modelId);
        if (gate != null) await gate!.future;
        if (resolveFailure != null) throw resolveFailure!;
        return File('${dir.path}/${spec.modelId}.glb')..writeAsBytesSync([1]);
      },
    );
  });
  tearDown(() async {
    await engine.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> ready() async {
    await engine.initialize();
    renderer.pushReady();
    await pumpEventQueue();
  }

  test('a downloadable model is fetched, then loaded from its local file with the fit the backend measured', () async {
    await ready();
    await engine.applyFilter(library.byFilterId('custom3d:r-hair')!.toArFilter());
    expect(resolved, ['r-hair']);
    final p = renderer.fitted.single;
    expect(p.id, 'r-hair');
    expect(p.filePath, '${dir.path}/r-hair.glb');
    expect(p.assetPath, isNull);
    expect(p.sourceArguments(), {'file': '${dir.path}/r-hair.glb'});
    expect(p.kind, ArFitKind.hair);
    expect(p.modelScale, 0.97);
    expect(p.occluders, hasLength(1));
  });

  test('a downloadable beard keeps its jaw morph, so it follows the mouth like a bundled one', () async {
    await ready();
    await engine.applyFilter(library.byFilterId('custom3d:r-beard')!.toArFilter());
    expect(renderer.fitted.single.jawMorph, 'jawOpen');
    expect(renderer.fitted.single.adaptChin, isTrue);
  });

  test('a bundled model is loaded from the app asset, never "downloaded"', () async {
    await ready();
    await engine.applyFilter(CustomArCatalog.classicShort.toArFilter());
    expect(resolved, isEmpty);
    expect(renderer.fitted.single.filePath, isNull);
    expect(renderer.fitted.single.sourceArguments(), {'asset': 'assets/models/3d/classic_short.glb'});
  });

  test('switching between models of one kind does not restart anything: the later choice wins', () async {
    await ready();
    gate = Completer<void>();
    final first = engine.applyFilter(library.byFilterId('custom3d:r-hair')!.toArFilter());
    await pumpEventQueue();
    final second = engine.applyFilter(library.byFilterId('custom3d:r-hair2')!.toArFilter());
    await pumpEventQueue();
    gate!.complete();
    await Future.wait([first, second]);
    expect(renderer.fitted.map((f) => f.id), ['r-hair2'], reason: 'the first download finished after the user moved on and was dropped');
    expect(engine.active[ArFitKind.hair]!.id, 'custom3d:r-hair2');
  });

  test('"none" while a download is running cancels it (nothing is shown afterwards)', () async {
    await ready();
    gate = Completer<void>();
    final pending = engine.applyFilter(library.byFilterId('custom3d:r-hair')!.toArFilter());
    await pumpEventQueue();
    await engine.applyFilter(null);
    gate!.complete();
    await pending;
    expect(renderer.fitted, isEmpty);
    expect(engine.active, isEmpty);
  });

  test('every failure of the model store is reported with its code and the filter is taken off again', () async {
    await ready();
    final failures = <CustomArFailure>[];
    final sub = engine.failures.listen(failures.add);
    for (final code in ['offline', 'corrupt', 'no_access', 'download_failed']) {
      resolveFailure = CustomArModelException(code);
      await engine.applyFilter(library.byFilterId('custom3d:r-hair')!.toArFilter());
      await pumpEventQueue();
      expect(engine.active, isEmpty, reason: code);
    }
    expect(failures.map((f) => f.code), ['offline', 'corrupt', 'no_access', 'download_failed']);
    expect(renderer.fitted, isEmpty);
    await sub.cancel();
  });

  test('a model chosen before the camera surface exists is downloaded right away and loaded when the renderer is ready', () async {
    await engine.initialize();
    await engine.applyFilter(library.byFilterId('custom3d:r-hair')!.toArFilter());
    await pumpEventQueue();
    expect(resolved, ['r-hair'], reason: 'the download started without waiting for the surface');
    expect(renderer.fitted, isEmpty);
    renderer.pushReady();
    await pumpEventQueue();
    expect(renderer.fitted.single.filePath, '${dir.path}/r-hair.glb');
  });

  test('a hairstyle and a beard (one bundled, one downloaded) are on together', () async {
    await ready();
    await engine.applyFilter(CustomArCatalog.classicShort.toArFilter());
    await engine.applyFilter(library.byFilterId('custom3d:r-beard')!.toArFilter());
    expect(renderer.fitted.map((f) => f.slot), ['hair', 'beard']);
    expect(engine.active.keys, unorderedEquals([ArFitKind.hair, ArFitKind.beard]));
  });

  test('an id that is not a custom filter, or that the library does not know, is refused', () async {
    await ready();
    expect(() => engine.applyFilter(const ArFilter(id: 'lens-1', name: 'x', categoryId: 'g', categoryName: 'c')), throwsA(isA<ArEngineUnavailable>()));
    expect(() => engine.applyFilter(const ArFilter(id: 'custom3d:unknown', name: 'x', categoryId: 'g', categoryName: 'c')), throwsA(isA<ArEngineUnavailable>()));
  });
}
