import 'dart:convert';
import 'dart:typed_data';

/// Why a GLB could not be read. [code] is stable; the native loader uses the same words (`model_invalid`).
class GlbFormatException implements Exception {
  const GlbFormatException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'GlbFormatException($code): $message';
}

class GlbMaterialInfo {
  const GlbMaterialInfo({required this.name, required this.alphaMode, required this.doubleSided, required this.hasBaseColorTexture});

  final String? name;

  /// `OPAQUE`, `MASK` or `BLEND` (glTF default `OPAQUE`).
  final String alphaMode;
  final bool doubleSided;
  final bool hasBaseColorTexture;
}

class GlbImageInfo {
  const GlbImageInfo({required this.mimeType, required this.width, required this.height, required this.byteLength});

  final String? mimeType;

  /// Null for formats whose size is not read here (only PNG headers are parsed).
  final int? width;
  final int? height;
  final int byteLength;

  /// Decoded RGBA size on the GPU without mipmaps (a mip chain adds about a third).
  int? get rgbaBytes => width == null || height == null ? null : width! * height! * 4;
}

class GlbMeshInfo {
  const GlbMeshInfo({required this.name, required this.vertexCount, required this.triangleCount, required this.hasNormals, required this.hasUv, required this.materialIndex});

  final String? name;
  final int vertexCount;
  final int triangleCount;
  final bool hasNormals;
  final bool hasUv;
  final int? materialIndex;
}

/// What a GLB contains, read WITHOUT any 3D engine: header, JSON chunk and the PNG headers of its textures. It backs the
/// asset-validation tests and the debug screen's model panel, and it tells us what Filament will be asked to load.
class GlbReport {
  const GlbReport({
    required this.totalBytes,
    required this.meshes,
    required this.materials,
    required this.images,
    required this.nodeCount,
    required this.extensionsUsed,
    required this.extensionsRequired,
    required this.generator,
    required this.boundsMin,
    required this.boundsMax,
    required this.hasSkins,
    required this.hasAnimations,
  });

  final int totalBytes;
  final List<GlbMeshInfo> meshes;
  final List<GlbMaterialInfo> materials;
  final List<GlbImageInfo> images;
  final int nodeCount;
  final List<String> extensionsUsed;
  final List<String> extensionsRequired;
  final String? generator;

  /// Axis-aligned bounds of every mesh's POSITION data in the glTF's own units (metres); null when no accessor had min/max.
  final List<double>? boundsMin;
  final List<double>? boundsMax;
  final bool hasSkins;
  final bool hasAnimations;

  int get vertexCount => meshes.fold(0, (a, m) => a + m.vertexCount);
  int get triangleCount => meshes.fold(0, (a, m) => a + m.triangleCount);
  int get textureBytesRgba => images.fold(0, (a, i) => a + (i.rgbaBytes ?? 0));

  /// Size of the bounds per axis (width, height, depth) in metres.
  List<double>? get size {
    final lo = boundsMin, hi = boundsMax;
    if (lo == null || hi == null) return null;
    return [hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]];
  }

  /// Required glTF extensions the renderer does not support: the model could not be shown faithfully.
  List<String> get unsupportedRequiredExtensions => extensionsRequired.where((e) => !supportedExtensions.contains(e)).toList();

  /// Extensions Filament's gltfio implements (the subset that matters for these models). KHR_materials_specular is read and
  /// applied; unlisted optional extensions are ignored by the loader without failing.
  static const supportedExtensions = {
    'KHR_materials_specular',
    'KHR_materials_ior',
    'KHR_materials_emissive_strength',
    'KHR_materials_unlit',
    'KHR_texture_transform',
    'KHR_mesh_quantization',
    'KHR_texture_basisu',
    'EXT_meshopt_compression',
  };

  /// Human-readable observations (not errors) about how the model will render.
  List<String> get notes {
    final out = <String>[];
    if (materials.isNotEmpty && materials.every((m) => m.alphaMode == 'BLEND')) {
      out.add('every material is alpha-BLENDed (sorted per object, not per pixel)');
    }
    if (materials.any((m) => m.doubleSided)) out.add('double-sided materials (back faces are drawn)');
    if (hasSkins) out.add('has skins');
    if (hasAnimations) out.add('has animations');
    if (unsupportedRequiredExtensions.isNotEmpty) out.add('requires unsupported extensions: ${unsupportedRequiredExtensions.join(', ')}');
    return out;
  }
}

/// Reads a binary glTF (GLB 2.0). Throws [GlbFormatException] for anything that is not a well-formed GLB.
abstract final class GlbInspector {
  static const _magic = 0x46546C67; // "glTF"
  static const _jsonChunk = 0x4E4F534A;
  static const _binChunk = 0x004E4942;
  static const maxBytes = 64 * 1024 * 1024;

  static GlbReport inspect(Uint8List bytes) {
    if (bytes.length > maxBytes) throw const GlbFormatException('model_too_large', 'The file is larger than 64 MB.');
    if (bytes.length < 20) throw const GlbFormatException('model_invalid', 'The file is too small to be a GLB.');
    final data = ByteData.sublistView(bytes);
    if (data.getUint32(0, Endian.little) != _magic) throw const GlbFormatException('model_invalid', 'Not a GLB (bad magic).');
    if (data.getUint32(4, Endian.little) != 2) throw const GlbFormatException('model_invalid', 'Only glTF 2.0 binary files are supported.');
    final declared = data.getUint32(8, Endian.little);
    if (declared < 20 || declared > bytes.length) throw const GlbFormatException('model_invalid', 'The file is truncated.');

    Map<String, Object?>? json;
    Uint8List? bin;
    var offset = 12;
    while (offset + 8 <= declared) {
      final length = data.getUint32(offset, Endian.little);
      final type = data.getUint32(offset + 4, Endian.little);
      final start = offset + 8;
      if (start + length > declared) throw const GlbFormatException('model_invalid', 'A chunk runs past the end of the file.');
      if (type == _jsonChunk && json == null) {
        try {
          final decoded = jsonDecode(utf8.decode(Uint8List.sublistView(bytes, start, start + length)));
          if (decoded is! Map<String, Object?>) throw const FormatException('root is not an object');
          json = decoded;
        } on FormatException catch (e) {
          throw GlbFormatException('model_invalid', 'The JSON chunk is not valid: ${e.message}');
        }
      } else if (type == _binChunk && bin == null) {
        bin = Uint8List.sublistView(bytes, start, start + length);
      }
      offset = start + ((length + 3) & ~3);
    }
    if (json == null) throw const GlbFormatException('model_invalid', 'The GLB has no JSON chunk.');
    return _report(json, bin, bytes.length);
  }

  static List<Map<String, Object?>> _list(Object? v) =>
      v is List ? v.whereType<Map>().map((m) => m.cast<String, Object?>()).toList() : const [];

  static GlbReport _report(Map<String, Object?> json, Uint8List? bin, int total) {
    final accessors = _list(json['accessors']);
    final bufferViews = _list(json['bufferViews']);
    final materialsJson = _list(json['materials']);
    final texturesJson = _list(json['textures']);

    final lo = <double>[double.infinity, double.infinity, double.infinity];
    final hi = <double>[-double.infinity, -double.infinity, -double.infinity];
    var boundsSeen = false;

    final meshes = <GlbMeshInfo>[];
    for (final mesh in _list(json['meshes'])) {
      for (final prim in _list(mesh['primitives'])) {
        final attrs = (prim['attributes'] as Map?)?.cast<String, Object?>() ?? const {};
        final posIndex = attrs['POSITION'];
        if (posIndex is! int || posIndex < 0 || posIndex >= accessors.length) {
          throw const GlbFormatException('model_invalid', 'A mesh primitive has no valid POSITION accessor.');
        }
        final pos = accessors[posIndex];
        final count = (pos['count'] as num?)?.toInt() ?? 0;
        final mode = (prim['mode'] as num?)?.toInt() ?? 4;
        var triangles = 0;
        if (mode == 4) {
          final idx = prim['indices'];
          final n = idx is int && idx >= 0 && idx < accessors.length ? ((accessors[idx]['count'] as num?)?.toInt() ?? 0) : count;
          triangles = n ~/ 3;
        }
        final mn = pos['min'], mx = pos['max'];
        if (mn is List && mx is List && mn.length == 3 && mx.length == 3) {
          boundsSeen = true;
          for (var i = 0; i < 3; i++) {
            final a = (mn[i] as num).toDouble(), b = (mx[i] as num).toDouble();
            if (a < lo[i]) lo[i] = a;
            if (b > hi[i]) hi[i] = b;
          }
        }
        meshes.add(GlbMeshInfo(
          name: mesh['name'] as String?,
          vertexCount: count,
          triangleCount: triangles,
          hasNormals: attrs.containsKey('NORMAL'),
          hasUv: attrs.containsKey('TEXCOORD_0'),
          materialIndex: (prim['material'] as num?)?.toInt(),
        ));
      }
    }
    if (meshes.isEmpty) throw const GlbFormatException('model_invalid', 'The GLB contains no mesh.');

    final materials = materialsJson.map((m) {
      final pbr = (m['pbrMetallicRoughness'] as Map?)?.cast<String, Object?>();
      return GlbMaterialInfo(
        name: m['name'] as String?,
        alphaMode: (m['alphaMode'] as String?) ?? 'OPAQUE',
        doubleSided: m['doubleSided'] == true,
        hasBaseColorTexture: pbr?['baseColorTexture'] != null,
      );
    }).toList();

    final images = <GlbImageInfo>[];
    for (final img in _list(json['images'])) {
      final viewIndex = img['bufferView'];
      final mime = img['mimeType'] as String?;
      if (viewIndex is! int || viewIndex < 0 || viewIndex >= bufferViews.length) {
        // An external or data-URI image: counted, size unknown.
        images.add(GlbImageInfo(mimeType: mime, width: null, height: null, byteLength: 0));
        continue;
      }
      final view = bufferViews[viewIndex];
      final byteOffset = (view['byteOffset'] as num?)?.toInt() ?? 0;
      final byteLength = (view['byteLength'] as num?)?.toInt() ?? 0;
      int? w, h;
      if (bin != null && byteOffset >= 0 && byteOffset + byteLength <= bin.length && byteLength >= 24 && mime == 'image/png') {
        final d = ByteData.sublistView(bin, byteOffset, byteOffset + byteLength);
        // PNG: 8-byte signature, then the IHDR chunk whose width/height are big-endian at 16 and 20.
        if (d.getUint32(0) == 0x89504E47 && d.getUint32(12) == 0x49484452) {
          w = d.getUint32(16);
          h = d.getUint32(20);
        }
      }
      images.add(GlbImageInfo(mimeType: mime, width: w, height: h, byteLength: byteLength));
    }
    // A texture must point at an existing image.
    for (final t in texturesJson) {
      final source = t['source'];
      if (source is int && (source < 0 || source >= images.length)) {
        throw const GlbFormatException('model_invalid', 'A texture refers to a missing image.');
      }
    }

    List<String> strings(Object? v) => v is List ? v.whereType<String>().toList() : const [];
    return GlbReport(
      totalBytes: total,
      meshes: meshes,
      materials: materials,
      images: images,
      nodeCount: _list(json['nodes']).length,
      extensionsUsed: strings(json['extensionsUsed']),
      extensionsRequired: strings(json['extensionsRequired']),
      generator: (json['asset'] as Map?)?['generator'] as String?,
      boundsMin: boundsSeen ? lo : null,
      boundsMax: boundsSeen ? hi : null,
      hasSkins: _list(json['skins']).isNotEmpty,
      hasAnimations: _list(json['animations']).isNotEmpty,
    );
  }
}
