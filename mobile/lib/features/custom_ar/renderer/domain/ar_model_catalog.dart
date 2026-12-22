/// Hairstyle or beard.
enum ArModelCategory { hairstyle, beard }

/// One bundled 3D model. The ten below are the Blender-generated GLBs (byte-identical copies of `lens_studio/assets/<id>/<id>.glb`,
/// never modified). They are rough prototypes, NOT production-quality assets.
class ArModel {
  const ArModel({required this.id, required this.name, required this.category, required this.sizeBytes});

  /// Also the file name stem: `assets/models/3d/<id>.glb`.
  final String id;
  final String name;
  final ArModelCategory category;

  /// The exact file size (a bundled-asset sanity check in the tests).
  final int sizeBytes;

  String get assetPath => '$assetDirectory/$id.glb';

  static const assetDirectory = 'assets/models/3d';

  @override
  bool operator ==(Object other) => other is ArModel && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The bundled models, in the order of the product brief.
abstract final class ArModelCatalog {
  static const classicShort = ArModel(id: 'classic_short', name: 'Classic Short', category: ArModelCategory.hairstyle, sizeBytes: 1127232);
  static const texturedCrop = ArModel(id: 'textured_crop', name: 'Textured Crop', category: ArModelCategory.hairstyle, sizeBytes: 1141792);
  static const sidePart = ArModel(id: 'side_part', name: 'Side Part', category: ArModelCategory.hairstyle, sizeBytes: 1193124);
  static const modernQuiff = ArModel(id: 'modern_quiff', name: 'Modern Quiff', category: ArModelCategory.hairstyle, sizeBytes: 1236728);
  static const curlyTop = ArModel(id: 'curly_top', name: 'Curly Top', category: ArModelCategory.hairstyle, sizeBytes: 1196424);
  static const lightStubble = ArModel(id: 'light_stubble', name: 'Light Stubble', category: ArModelCategory.beard, sizeBytes: 1458860);
  static const shortBoxedBeard = ArModel(id: 'short_boxed_beard', name: 'Short Boxed Beard', category: ArModelCategory.beard, sizeBytes: 2791844);
  static const fullBeard = ArModel(id: 'full_beard', name: 'Full Beard', category: ArModelCategory.beard, sizeBytes: 2956376);
  static const goatee = ArModel(id: 'goatee', name: 'Goatee', category: ArModelCategory.beard, sizeBytes: 2095176);
  static const mustache = ArModel(id: 'mustache', name: 'Mustache', category: ArModelCategory.beard, sizeBytes: 1495916);

  static const List<ArModel> all = [
    classicShort,
    texturedCrop,
    sidePart,
    modernQuiff,
    curlyTop,
    lightStubble,
    shortBoxedBeard,
    fullBeard,
    goatee,
    mustache,
  ];

  static Iterable<ArModel> byCategory(ArModelCategory c) => all.where((m) => m.category == c);

  static ArModel? byId(String id) {
    for (final m in all) {
      if (m.id == id) return m;
    }
    return null;
  }
}
