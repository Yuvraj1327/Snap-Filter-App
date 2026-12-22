import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_bundled.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/models/filter_models.dart';

final _sha = 'a' * 64;

Map<String, Object?> model({String? sha, int bytes = 1000, Map<String, Object?>? fit}) => {
      'sha256': sha ?? _sha,
      'bytes': bytes,
      'triangles': 1234,
      'fit': fit ??
          {
            'kind': 'hair',
            'offsetCm': [0.0, 2.7, -4.2],
            'modelScale': 0.97,
            'occluders': [
              {'centerM': [0, 0, 0], 'radiiM': [0.078, 0.115, 0.095], 'minYM': -0.02, 'scale': 0.985},
            ],
          },
    };

FilterSummary summary({String id = 'f1', String name = 'Pompadour', String kind = 'hair', Object? model_, bool noModel = false}) => FilterSummary.fromJson({
      'id': id,
      'name': name,
      'category_id': 'c',
      'category_name': 'Hairstyles',
      'thumbnail_url': 'https://s/t.jpg',
      'sort_order': 0,
      'updated_at': '2026-12-01T10:00:00Z',
      'provider': 'custom_3d',
      'kind': kind,
      if (!noModel) 'model': model_ ?? model(),
    });

void main() {
  group('bundled filters (assets/models/3d/fit.json)', () {
    final json = (jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>();
    final specs = bundledSpecsFromFitJson(json);

    test('are the ten essential models: five hairstyles and five beards, each with a name, a thumbnail and a hash', () {
      expect(specs, hasLength(15));
      expect(specs.where((s) => s.kind == ArFitKind.hair), hasLength(10));
      expect(specs.where((s) => s.kind == ArFitKind.beard), hasLength(5));
      for (final s in specs) {
        expect(s.isBundled, isTrue);
        expect(s.name, isNotEmpty);
        expect(s.sha256, isNotNull, reason: s.modelId);
        expect(File(s.thumbnailAsset!).existsSync(), isTrue, reason: s.thumbnailAsset);
      }
      expect(specs.map((s) => s.name), containsAll(['Classic Short', 'Textured Crop', 'Side Part', 'Modern Quiff', 'Light Stubble', 'Goatee']));
    });

    test('the hash in fit.json is the hash of the file that ships (so a downloaded copy can be recognised as the same model)', () {
      final models = (json['models'] as Map).cast<String, Map>();
      for (final e in models.entries) {
        final file = File(e.value['asset'] as String);
        expect(crypto.sha256.convert(file.readAsBytesSync()).toString(), e.value['sha256'], reason: e.key);
      }
    });

    test('every bundled model is fitted by the same automatic profile as a downloaded one (no hand-tuned offsets)', () {
      final profiles = ArFitProfiles.parse(json);
      for (final p in profiles.byId.values) {
        expect(p.offsetCm, p.kind == ArFitKind.hair ? [0.0, 2.7, -4.2] : [0.0, 2.45, -3.9], reason: p.id);
        expect(p.occluders, hasLength(1));
        if (p.kind == ArFitKind.beard) expect(p.jawMorph, 'jawOpen');
      }
    });
  });

  group('CustomArFilterSpec.fromSummary', () {
    test('a published model becomes a downloadable spec with the catalogue id and its measured hash', () {
      final spec = CustomArFilterSpec.fromSummary(summary())!;
      expect(spec.filterId, 'custom3d:f1');
      expect(spec.origin, CustomArOrigin.remote);
      expect(spec.kind, ArFitKind.hair);
      expect(spec.sha256, _sha);
      expect(spec.categoryName, 'Hairstyles');
      expect(spec.kindLabel, '3D Hairstyle');
      expect(spec.toArFilter().id, 'custom3d:f1');
      expect(spec.thumbnailUrl, 'https://s/t.jpg');
    });

    test('anything without usable model data is not offered (never half-listed)', () {
      expect(CustomArFilterSpec.fromSummary(summary(noModel: true)), isNull);
      expect(CustomArFilterSpec.fromSummary(summary(model_: model(sha: 'xyz'))), isNull, reason: 'bad hash');
      expect(CustomArFilterSpec.fromSummary(summary(model_: model(bytes: 0))), isNull);
      expect(CustomArFilterSpec.fromSummary(summary(model_: model(bytes: 200 * 1024 * 1024))), isNull);
      expect(CustomArFilterSpec.fromSummary(summary(kind: 'cap')), isNull, reason: 'unknown kind');
      expect(
        CustomArFilterSpec.fromSummary(summary(model_: model(fit: {'kind': 'hair', 'offsetCm': [0, double.nan, 0]}))),
        isNull,
        reason: 'the fit is validated before it is offered',
      );
    });

    test('a 2D or Snap filter is never turned into a 3D spec', () {
      final twoD = FilterSummary.fromJson({
        'id': 'x', 'name': 'x', 'category_id': 'c', 'category_name': 'Hairstyles', 'thumbnail_url': null, 'sort_order': 0,
        'updated_at': null, 'provider': 'overlay_2d', 'model': model(),
      });
      expect(twoD.isCustom3d, isFalse);
      expect(CustomArFilterSpec.fromSummary(twoD), isNull);
    });
  });

  group('CustomArLibrary', () {
    test('lists bundled models first and finds any of them by filter id', () {
      final lib = CustomArLibrary.merge(bundled: CustomArCatalog.all, remote: [CustomArFilterSpec.fromSummary(summary())!]);
      expect(lib.all.map((s) => s.filterId), ['custom3d:classic_short', 'custom3d:short_boxed_beard', 'custom3d:f1']);
      expect(lib.byFilterId('custom3d:f1')!.name, 'Pompadour');
      expect(lib.byFilterId('custom3d:nope'), isNull);
      expect(lib.byFilterId('lens-1'), isNull);
      expect(lib.byFilterId(null), isNull);
      expect(lib.ofKind(ArFitKind.hair).map((s) => s.modelId), ['classic_short', 'f1']);
    });

    test('a catalogue model that is byte-identical to a bundled one is listed once, as the bundled one (no download needed)', () {
      const bundled = CustomArFilterSpec(modelId: 'classic_short', name: 'Classic Short', kind: ArFitKind.hair, sha256: 'b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0');
      final same = CustomArFilterSpec.fromSummary(summary(id: 'dup', model_: model(sha: 'b0' * 32)))!;
      final other = CustomArFilterSpec.fromSummary(summary(id: 'new'))!;
      final lib = CustomArLibrary.merge(bundled: [bundled], remote: [same, other]);
      expect(lib.all.map((s) => s.modelId), ['classic_short', 'new']);
    });

    test('the prototype library has the two phase 4 filters, so the custom camera is never empty', () {
      expect(CustomArLibrary.prototype.all, hasLength(2));
    });
  });
}
