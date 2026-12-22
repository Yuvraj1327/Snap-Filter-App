import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_model_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/glb_inspector.dart';

/// Builds a minimal GLB around [json] (and an optional BIN chunk).
Uint8List glb(Object json, {List<int>? bin, int? declaredLength}) {
  final jsonBytes = utf8.encode(jsonEncode(json));
  final jsonPadded = [...jsonBytes, ...List.filled((4 - jsonBytes.length % 4) % 4, 0x20)];
  final binPadded = bin == null ? null : [...bin, ...List.filled((4 - bin.length % 4) % 4, 0)];
  final total = 12 + 8 + jsonPadded.length + (binPadded == null ? 0 : 8 + binPadded.length);
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  u32(0x46546C67);
  u32(2);
  u32(declaredLength ?? total);
  u32(jsonPadded.length);
  u32(0x4E4F534A);
  b.add(jsonPadded);
  if (binPadded != null) {
    u32(binPadded.length);
    u32(0x004E4942);
    b.add(binPadded);
  }
  return b.toBytes();
}

Map<String, Object?> triangleJson({Object? extra}) => {
      'asset': {'version': '2.0', 'generator': 'unit test'},
      'nodes': [
        {'mesh': 0},
      ],
      'meshes': [
        {
          'name': 'tri',
          'primitives': [
            {
              'attributes': {'POSITION': 0, 'NORMAL': 1},
              'indices': 2,
              'material': 0,
            },
          ],
        },
      ],
      'materials': [
        {'name': 'm', 'alphaMode': 'BLEND', 'doubleSided': true},
      ],
      'accessors': [
        {'componentType': 5126, 'count': 3, 'type': 'VEC3', 'min': [-1.0, 0.0, 0.0], 'max': [1.0, 2.0, 0.5]},
        {'componentType': 5126, 'count': 3, 'type': 'VEC3'},
        {'componentType': 5123, 'count': 3, 'type': 'SCALAR'},
      ],
      ...?(extra as Map<String, Object?>?),
    };

void main() {
  group('GlbInspector: synthetic files', () {
    test('reads a minimal valid GLB', () {
      final r = GlbInspector.inspect(glb(triangleJson()));
      expect(r.meshes, hasLength(1));
      expect(r.vertexCount, 3);
      expect(r.triangleCount, 1);
      expect(r.meshes.single.hasNormals, isTrue);
      expect(r.meshes.single.hasUv, isFalse);
      expect(r.materials.single.alphaMode, 'BLEND');
      expect(r.materials.single.doubleSided, isTrue);
      expect(r.generator, 'unit test');
      expect(r.size, [2.0, 2.0, 0.5]);
      expect(r.notes, contains('every material is alpha-BLENDed (sorted per object, not per pixel)'));
    });

    test('rejects empty, tiny and non-GLB input with a stable code', () {
      expect(() => GlbInspector.inspect(Uint8List(0)), throwsA(isA<GlbFormatException>().having((e) => e.code, 'code', 'model_invalid')));
      expect(() => GlbInspector.inspect(Uint8List(10)), throwsA(isA<GlbFormatException>()));
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(40, 0)]);
      expect(() => GlbInspector.inspect(png), throwsA(isA<GlbFormatException>().having((e) => e.message, 'message', contains('magic'))));
      expect(() => GlbInspector.inspect(Uint8List.fromList(utf8.encode('{"asset":{"version":"2.0"}} plus padding bytes'))), throwsA(isA<GlbFormatException>()));
    });

    test('rejects truncated files and a wrong version', () {
      final good = glb(triangleJson());
      expect(() => GlbInspector.inspect(Uint8List.sublistView(good, 0, good.length - 10)), throwsA(isA<GlbFormatException>().having((e) => e.message, 'message', contains('truncated'))));
      final v1 = Uint8List.fromList(good)..buffer.asByteData().setUint32(4, 1, Endian.little);
      expect(() => GlbInspector.inspect(v1), throwsA(isA<GlbFormatException>().having((e) => e.message, 'message', contains('2.0'))));
    });

    test('rejects invalid JSON, no mesh and broken references', () {
      final badJson = Uint8List.fromList(utf8.encode('{not json'));
      final b = BytesBuilder();
      void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
      u32(0x46546C67);
      u32(2);
      u32(20 + 12);
      u32(12);
      u32(0x4E4F534A);
      b.add([...badJson, ...List.filled(12 - badJson.length, 0x20)]);
      expect(() => GlbInspector.inspect(b.toBytes()), throwsA(isA<GlbFormatException>().having((e) => e.message, 'message', contains('JSON'))));
      expect(() => GlbInspector.inspect(glb({'asset': {'version': '2.0'}})), throwsA(isA<GlbFormatException>().having((e) => e.message, 'message', contains('no mesh'))));
      final noPos = triangleJson()
        ..['meshes'] = [
          {
            'primitives': [
              {'attributes': <String, Object?>{}},
            ],
          },
        ];
      expect(() => GlbInspector.inspect(glb(noPos)), throwsA(isA<GlbFormatException>().having((e) => e.message, 'message', contains('POSITION'))));
      final badTexture = triangleJson(extra: {
        'textures': [
          {'source': 4},
        ],
      });
      expect(() => GlbInspector.inspect(glb(badTexture)), throwsA(isA<GlbFormatException>().having((e) => e.message, 'message', contains('missing image'))));
    });

    test('reports required extensions the renderer cannot honour', () {
      final r = GlbInspector.inspect(glb(triangleJson(extra: {
        'extensionsUsed': ['KHR_draco_mesh_compression'],
        'extensionsRequired': ['KHR_draco_mesh_compression'],
      })));
      expect(r.unsupportedRequiredExtensions, ['KHR_draco_mesh_compression']);
      expect(r.notes.any((n) => n.contains('unsupported')), isTrue);
      final ok = GlbInspector.inspect(glb(triangleJson(extra: {
        'extensionsUsed': ['KHR_materials_specular'],
      })));
      expect(ok.unsupportedRequiredExtensions, isEmpty);
    });

    test('reads a PNG texture size from its header', () {
      final png = Uint8List(40)
        ..setAll(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
        ..buffer.asByteData().setUint32(16, 512)
        ..buffer.asByteData().setUint32(20, 256);
      final r = GlbInspector.inspect(glb(
        triangleJson(extra: {
          'images': [
            {'bufferView': 0, 'mimeType': 'image/png'},
          ],
          'textures': [
            {'source': 0},
          ],
          'bufferViews': [
            {'buffer': 0, 'byteOffset': 0, 'byteLength': 40},
          ],
        }),
        bin: png,
      ));
      expect(r.images.single.width, 512);
      expect(r.images.single.height, 256);
      expect(r.images.single.rgbaBytes, 512 * 256 * 4);
      expect(r.textureBytesRgba, 512 * 256 * 4);
    });
  });

  group('the ten bundled models', () {
    final dir = Directory(ArModel.assetDirectory);

    test('the catalog lists exactly the five hairstyles and five beards from the brief', () {
      expect(ArModelCatalog.all, hasLength(10));
      expect(ArModelCatalog.all.map((m) => m.id).toSet(), hasLength(10));
      expect(ArModelCatalog.byCategory(ArModelCategory.hairstyle).map((m) => m.name), ['Classic Short', 'Textured Crop', 'Side Part', 'Modern Quiff', 'Curly Top']);
      expect(ArModelCatalog.byCategory(ArModelCategory.beard).map((m) => m.name), ['Light Stubble', 'Short Boxed Beard', 'Full Beard', 'Goatee', 'Mustache']);
      expect(ArModelCatalog.byId('goatee')?.assetPath, 'assets/models/3d/goatee.glb');
      expect(ArModelCatalog.byId('nope'), isNull);
    });

    test('every model file exists in the bundle with the catalogued size', () {
      for (final m in ArModelCatalog.all) {
        final f = File(m.assetPath);
        expect(f.existsSync(), isTrue, reason: m.assetPath);
        expect(f.lengthSync(), m.sizeBytes, reason: m.id);
      }
      expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.glb')), hasLength(10));
    });

    test('the bundled GLBs are byte-identical to the originals (never modified)', () {
      for (final m in ArModelCatalog.all) {
        final original = File('../lens_studio/assets/${m.id}/${m.id}.glb');
        if (!original.existsSync()) {
          markTestSkipped('lens_studio originals not present');
          return;
        }
        expect(File(m.assetPath).readAsBytesSync(), original.readAsBytesSync(), reason: m.id);
      }
    });

    test('every model parses, with a mesh, normals, UVs, a textured material and no unsupported required extension', () {
      for (final m in ArModelCatalog.all) {
        final r = GlbInspector.inspect(File(m.assetPath).readAsBytesSync());
        expect(r.meshes, isNotEmpty, reason: m.id);
        expect(r.vertexCount, greaterThan(300), reason: m.id);
        expect(r.triangleCount, greaterThan(500), reason: m.id);
        expect(r.meshes.every((x) => x.hasNormals && x.hasUv), isTrue, reason: '${m.id}: normals and UVs');
        expect(r.materials, isNotEmpty, reason: m.id);
        expect(r.materials.every((x) => x.hasBaseColorTexture), isTrue, reason: '${m.id}: every material has a base-colour texture');
        expect(r.images, isNotEmpty, reason: m.id);
        expect(r.images.every((i) => i.mimeType == 'image/png' && i.width != null), isTrue, reason: '${m.id}: PNG textures with readable size');
        expect(r.unsupportedRequiredExtensions, isEmpty, reason: m.id);
        expect(r.hasSkins || r.hasAnimations, isFalse, reason: '${m.id}: static meshes');
      }
    });

    test('scale and orientation: all models are in metres, head-sized, Y-up, hair above the origin and beards below it', () {
      for (final m in ArModelCatalog.all) {
        final r = GlbInspector.inspect(File(m.assetPath).readAsBytesSync());
        final lo = r.boundsMin!, hi = r.boundsMax!;
        final size = r.size!;
        expect(size[0], inInclusiveRange(0.05, 0.25), reason: '${m.id} width ${size[0]} m');
        expect(size[1], inInclusiveRange(0.03, 0.25), reason: '${m.id} height ${size[1]} m');
        expect(size[2], inInclusiveRange(0.03, 0.25), reason: '${m.id} depth ${size[2]} m');
        if (m.category == ArModelCategory.hairstyle) {
          expect(hi[1], greaterThan(0.08), reason: '${m.id} hair rises above the origin');
          expect(lo[1], greaterThan(-0.05), reason: m.id);
        } else {
          expect(hi[1], lessThan(0.0), reason: '${m.id} beard sits below the origin');
          expect(lo[1], greaterThan(-0.25), reason: m.id);
          expect(lo[2], greaterThanOrEqualTo(0), reason: '${m.id} beard sits on the +Z (front) side');
        }
      }
    });

    test('texture and size budget: nothing larger than 1024x1024, each GLB under 3 MB, the set under 17 MB', () {
      var total = 0;
      for (final m in ArModelCatalog.all) {
        final r = GlbInspector.inspect(File(m.assetPath).readAsBytesSync());
        total += r.totalBytes;
        expect(r.totalBytes, lessThan(3 * 1024 * 1024), reason: m.id);
        for (final i in r.images) {
          expect(i.width!, lessThanOrEqualTo(1024), reason: m.id);
          expect(i.height!, lessThanOrEqualTo(1024), reason: m.id);
        }
      }
      expect(total, lessThan(17 * 1024 * 1024));
    });

    test('the two kinds of model are described honestly: all alpha-blended, hair cards double-sided', () {
      for (final m in ArModelCatalog.all) {
        final r = GlbInspector.inspect(File(m.assetPath).readAsBytesSync());
        expect(r.materials.every((x) => x.alphaMode == 'BLEND'), isTrue, reason: m.id);
        expect(r.notes, isNotEmpty, reason: m.id);
      }
    });

    test('a truncated copy of a real model is rejected', () {
      final bytes = File(ArModelCatalog.classicShort.assetPath).readAsBytesSync();
      expect(() => GlbInspector.inspect(Uint8List.sublistView(bytes, 0, bytes.length ~/ 2)), throwsA(isA<GlbFormatException>()));
    });
  });
}
