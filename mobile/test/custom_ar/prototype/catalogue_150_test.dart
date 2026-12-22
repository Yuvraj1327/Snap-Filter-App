import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/glb_inspector.dart';

/// The 150-model catalogue (lens_studio/catalog/catalog.json, built by lens_studio/tools/build_catalog.py): every shipping GLB is
/// opened with the app's own GLB reader, the same checks the renderer's native validator makes. Skipped when the (large, not
/// bundled) catalogue is not on this machine.
void main() {
  final manifest = File('../lens_studio/catalog/catalog.json');
  if (!manifest.existsSync()) {
    test('the 150-model catalogue', () {}, skip: 'lens_studio/catalog/catalog.json is not present');
    return;
  }
  final items = ((jsonDecode(manifest.readAsStringSync()) as Map)['items'] as List).cast<Map<String, dynamic>>();

  test('exactly 100 hairstyles and 50 beards, every id and name unique', () {
    expect(items, hasLength(150));
    expect(items.where((i) => i['kind'] == 'hair'), hasLength(100));
    expect(items.where((i) => i['kind'] == 'beard'), hasLength(50));
    expect(items.map((i) => i['id']).toSet(), hasLength(150));
    expect(items.map((i) => (i['name'] as String).toLowerCase()).toSet(), hasLength(150));
    expect(items.every((i) => i['type'] == '3D AR'), isTrue);
  });

  test('the named hairstyles and beards of the brief are all there', () {
    final names = items.map((i) => i['name']).toSet();
    for (final n in [
      'Classic Short', 'Textured Crop', 'Side Part', 'Modern Quiff', 'Pompadour', 'Undercut', 'Slick Back', 'Curly Top', 'Wavy Medium', 'Long Layered', //
      'Light Stubble', 'Short Boxed Beard', 'Full Beard', 'Goatee', 'Mustache', 'Van Dyke', 'Circle Beard', 'Balbo', 'Anchor Beard', 'Extended Goatee',
    ]) {
      expect(names, contains(n));
    }
  });

  test('every model is a valid, render-compatible GLB with its own textures, matching the manifest byte for byte', () {
    for (final i in items) {
      final id = i['id'] as String;
      final file = File('../${i['model']}');
      expect(file.existsSync(), isTrue, reason: id);
      final bytes = file.readAsBytesSync();
      expect(bytes.length, i['bytes'], reason: id);
      expect(crypto.sha256.convert(bytes).toString(), i['sha256'], reason: id);
      final r = GlbInspector.inspect(bytes);
      expect(r.meshes, isNotEmpty, reason: id);
      expect(r.meshes.every((m) => m.hasNormals && m.hasUv), isTrue, reason: '$id normals + UVs');
      expect(r.materials.every((m) => m.hasBaseColorTexture), isTrue, reason: '$id textured materials');
      expect(r.images.every((m) => m.mimeType == 'image/png' && m.width != null && m.width! <= 2048), isTrue, reason: '$id textures');
      expect(r.unsupportedRequiredExtensions, isEmpty, reason: id);
      expect(r.hasSkins || r.hasAnimations, isFalse, reason: '$id is static');
      expect(r.totalBytes, lessThan(8 * 1024 * 1024), reason: '$id mobile size budget');
      final size = r.size!;
      expect(size[0], inInclusiveRange(0.01, 0.5), reason: '$id width');
      expect(size[1], inInclusiveRange(0.01, 0.5), reason: '$id height');
      expect(i['analysis']['status'], 'ok', reason: id);
    }
  });

  test('every beard ships with its jaw morph target (the mouth follows the face); no hairstyle has one', () {
    for (final i in items) {
      final text = latin1.decode(File('../${i['model']}').readAsBytesSync());
      expect(text.contains('"jawOpen"'), i['kind'] == 'beard', reason: i['id'] as String);
    }
  });

  test('every model has a thumbnail and two previews, and says honestly that they are mannequin renders', () {
    for (final i in items) {
      expect(File('../${i['thumbnail']}').existsSync(), isTrue, reason: i['id'] as String);
      for (final p in (i['previews'] as List)) {
        expect(File('../$p').existsSync(), isTrue, reason: '$p');
      }
      expect(i['previewKind'], 'mannequin_render');
    }
  });

  test('the bundled models are the ten originals plus the five generated hairstyles of the remaining bundled 2D filters, and only they', () {
    final bundled = items.where((i) => i['bundled'] == true).map((i) => i['id']).toSet();
    expect(bundled, {
      'classic_short', 'textured_crop', 'side_part', 'modern_quiff', 'curly_top', 'light_stubble', 'short_boxed_beard', 'full_beard', 'goatee', 'mustache', //
      'pompadour', 'undercut', 'slick_back', 'wavy_medium', 'long_layered',
    });
    expect(items.where((i) => i['origin'] == 'original'), hasLength(10));
  });

  test('the models are geometrically distinct: no two share a hash, and none is a recolour (different triangle/vertex counts or bounds)', () {
    expect(items.map((i) => i['sha256']).toSet(), hasLength(150));
    final shapes = <String>{};
    for (final i in items) {
      final s = i['analysis']['stats'] as Map;
      shapes.add('${s['triangles']}-${s['vertices']}-${(s['boundsMax'] as List).join(',')}-${(s['boundsMin'] as List).join(',')}');
    }
    expect(shapes, hasLength(150));
  });
}
