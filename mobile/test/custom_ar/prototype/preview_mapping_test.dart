import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_bundled.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/features/filters/data/bundled_filters.dart';

/// Every bundled 3D filter has its OWN realistic human preview, and the preview and the model that goes on the face are tied by the
/// same id: a hairstyle preview can never be shown while another model is applied. The preview is a picture for lists only.
void main() {
  final fit = (jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>();
  final models = (fit['models'] as Map).cast<String, Map>();
  final specs = bundledSpecsFromFitJson(fit);

  const hairstyles = ['classic_short', 'textured_crop', 'side_part', 'modern_quiff', 'curly_top', 'pompadour', 'undercut', 'slick_back', 'wavy_medium', 'long_layered'];
  const beards = ['light_stubble', 'short_boxed_beard', 'full_beard', 'goatee', 'mustache'];

  test('the bundled catalogue is the ten hairstyles and the five beards, each with a preview and a model', () {
    expect(models.keys.toSet(), {...hairstyles, ...beards});
    expect(specs.map((s) => s.modelId).toSet(), {...hairstyles, ...beards});
    for (final id in hairstyles) {
      expect(models[id]!['kind'], 'hair', reason: id);
    }
    for (final id in beards) {
      expect(models[id]!['kind'], 'beard', reason: id);
    }
  });

  test('each filter id maps to its own preview picture and its own model file, by the same id', () {
    for (final spec in specs) {
      final id = spec.modelId;
      final entry = models[id]!;
      expect(spec.filterId, 'custom3d:$id');
      expect(spec.toArFilter().id, 'custom3d:$id', reason: 'the id the camera applies');
      // The preview is named after the filter, in the previews folder; the model is a .glb named after the same filter.
      expect(spec.thumbnailAsset, 'assets/models/previews/$id.webp', reason: id);
      expect(entry['thumbnail'], spec.thumbnailAsset);
      final glb = entry['asset'] as String;
      expect(glb, anyOf('assets/models/3d/$id.glb', 'assets/models/generated/$id.glb', 'assets/models/derived/${id}_jaw.glb'), reason: id);
      expect(File(glb).existsSync(), isTrue, reason: '$id model');
      expect(File(spec.thumbnailAsset!).existsSync(), isTrue, reason: '$id preview');
      // A picture is never the effect.
      expect(spec.thumbnailAsset, isNot(endsWith('.glb')));
      expect(glb, isNot(endsWith('.webp')));
    }
  });

  test('no two filters share a preview, and the previews folder holds exactly these fifteen (no stray or unmapped picture)', () {
    final used = specs.map((s) => s.thumbnailAsset).toList();
    expect(used.toSet(), hasLength(used.length));
    final onDisk = Directory('assets/models/previews').listSync().whereType<File>().map((f) => f.path.split('/').last).toSet();
    expect(onDisk, {for (final s in specs) '${s.modelId}.webp'});
  });

  test('the previews are real 512 px square WebP pictures, small enough to load instantly (not mannequin renders, not placeholders)', () {
    final sizes = <int>{};
    for (final spec in specs) {
      final bytes = File(spec.thumbnailAsset!).readAsBytesSync();
      expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF', reason: spec.modelId);
      expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WEBP', reason: spec.modelId);
      expect(bytes.length, inInclusiveRange(8 * 1024, 80 * 1024), reason: '${spec.modelId} is optimised');
      // VP8 (lossy) canvas size: 14 bits width/height little endian after the 0x9d012a start code.
      final at = _find(bytes, const [0x9d, 0x01, 0x2a]);
      expect(at, greaterThan(0), reason: '${spec.modelId} is a lossy WebP');
      final w = (bytes[at + 3] | (bytes[at + 4] << 8)) & 0x3fff;
      final h = (bytes[at + 5] | (bytes[at + 6] << 8)) & 0x3fff;
      expect([w, h], [512, 512], reason: spec.modelId);
      sizes.add(bytes.length);
    }
    expect(sizes, hasLength(specs.length), reason: 'fifteen different pictures');
  });

  test('every bundled 2D filter has its 3D counterpart under the same name and kind, so none is left as a 2D-only look', () {
    final byName = {for (final s in specs) s.modelId: s};
    for (final f in bundledFilters) {
      final spec = byName[f.slug];
      expect(spec, isNotNull, reason: '${f.slug} (${f.name}) has no 3D model');
      expect(spec!.name, f.name, reason: f.slug);
      expect(spec.kind == ArFitKind.beard, f.isBeard, reason: f.slug);
      // The ids stay in two separate namespaces: the 2D filter is kept as the fallback, the 3D one is a different filter.
      expect(spec.filterId, 'custom3d:${f.slug}');
      expect(f.id, 'bundled-${f.slug}');
    }
    expect(bundledFilters, hasLength(15));
    expect(specs, hasLength(bundledFilters.length));
  });

  test('the old mannequin renders are not shown any more', () {
    for (final spec in specs) {
      expect(spec.thumbnailAsset, isNot(contains('/thumbs/')));
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('assets/models/previews/'));
    expect(pubspec, isNot(contains('assets/models/thumbs/')));
  });

  test('the prototype constants point at the same previews as fit.json', () {
    expect(CustomArCatalog.classicShort.thumbnailAsset, 'assets/models/previews/classic_short.webp');
    expect(CustomArCatalog.shortBoxedBeard.thumbnailAsset, 'assets/models/previews/short_boxed_beard.webp');
  });
}

int _find(List<int> bytes, List<int> pattern) {
  for (var i = 0; i <= bytes.length - pattern.length; i++) {
    var ok = true;
    for (var j = 0; j < pattern.length; j++) {
      if (bytes[i + j] != pattern[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}
