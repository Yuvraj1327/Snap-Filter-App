/// What kind of thing a fitted model is: it decides which part of the face it follows.
enum ArFitKind { hair, beard }

/// A depth-only ellipsoid, in the model's own space (metres), that hides the part of the model behind the head.
class ArOccluder {
  const ArOccluder({required this.centerM, required this.radiiM, this.minYM = -1, this.scale = 0.985});

  final List<double> centerM;
  final List<double> radiiM;

  /// Everything lower than this (model-space y) is flattened, so a skull occluder does not reach over the jaw.
  final double minYM;
  final double scale;

  Map<String, Object?> toMap() => {'centerM': centerM, 'radiiM': radiiM, 'minYM': minYM, 'scale': scale};
}

/// How one model is fitted to a tracked face. Loaded from `assets/models/3d/fit.json`; the maths lives natively
/// (`FaceFit.kt` / `FaceFit.swift`) and is documented in `docs/CUSTOM_AR_PROTOTYPE.md`.
class ArFitProfile {
  const ArFitProfile({
    required this.id,
    required this.kind,
    this.assetPath,
    this.filePath,
    required this.offsetCm,
    this.modelScale = 1,
    this.adaptWidth = true,
    this.adaptChin = false,
    this.chinModelYCm = -11.8,
    this.adaptRange = 0.10,
    this.jawMorph,
    this.jawGain = 1.2,
    this.occluders = const [],
    this.slotName,
  });

  /// The model id (`classic_short`).
  final String id;
  final ArFitKind kind;

  /// The Flutter asset to load (a model bundled with the app). For a beard with a jaw morph this is the derived `*_jaw.glb`.
  final String? assetPath;

  /// A downloaded, verified model in the app's private storage (a model that is not bundled). Exactly one of [assetPath] and
  /// [filePath] is set; the native side only reads files inside the app's own directories.
  final String? filePath;

  /// The native slot this model goes into when it is not the one of its [kind]: a moustache is fitted like a beard but has its own
  /// slot, so a beard and a moustache can be on the face together. Null = the slot of the kind.
  final String? slotName;

  /// The same profile in another native slot (same fit maths).
  ArFitProfile inSlot(String slot) => ArFitProfile(
        id: id,
        kind: kind,
        assetPath: assetPath,
        filePath: filePath,
        offsetCm: offsetCm,
        modelScale: modelScale,
        adaptWidth: adaptWidth,
        adaptChin: adaptChin,
        chinModelYCm: chinModelYCm,
        adaptRange: adaptRange,
        jawMorph: jawMorph,
        jawGain: jawGain,
        occluders: occluders,
        slotName: slot,
      );

  /// The same profile pointing at a local file instead (used once a model has been downloaded and verified).
  ArFitProfile withFile(String path) => ArFitProfile(
        id: id,
        kind: kind,
        filePath: path,
        offsetCm: offsetCm,
        modelScale: modelScale,
        adaptWidth: adaptWidth,
        adaptChin: adaptChin,
        chinModelYCm: chinModelYCm,
        adaptRange: adaptRange,
        jawMorph: jawMorph,
        jawGain: jawGain,
        occluders: occluders,
        slotName: slotName,
      );

  /// Channel arguments that say where the model comes from.
  Map<String, Object?> sourceArguments() => {
        if (filePath != null) 'file': filePath else 'asset': assetPath,
      };

  /// Where the model origin sits in MediaPipe's canonical face frame, centimetres.
  final List<double> offsetCm;
  final double modelScale;
  final bool adaptWidth;
  final bool adaptChin;
  final double chinModelYCm;
  final double adaptRange;

  /// Name of the glTF morph target that opens the jaw (driven by the `jawOpen` blendshape), or null.
  final String? jawMorph;
  final double jawGain;
  final List<ArOccluder> occluders;

  /// The native slot name: one slot per layer (hair, beard, moustache), so they can all be on screen together.
  String get slot => slotName ?? kind.name;

  Map<String, Object?> toChannelMap() => {
        'kind': kind.name,
        'offsetCm': offsetCm,
        'modelScale': modelScale,
        'adaptWidth': adaptWidth,
        'adaptChin': adaptChin,
        'chinModelYCm': chinModelYCm,
        'adaptRange': adaptRange,
        'jawMorph': ?jawMorph,
        'jawGain': jawGain,
        'occluders': [for (final o in occluders) o.toMap()],
      };

  static List<double> _vec3(Object? v, String what) {
    if (v is! List || v.length != 3 || v.any((e) => e is! num || !e.isFinite)) {
      throw FormatException('$what must be three finite numbers');
    }
    return [for (final e in v) (e as num).toDouble()];
  }

  /// Throws [FormatException] for anything that is not a usable profile (the native side validates again).
  ///
  /// [json] is either an entry of the bundled `fit.json` (with an `asset`), or the backend's measured fit of a downloaded model
  /// (no `asset`: the file is attached later with [withFile]).
  factory ArFitProfile.fromJson(String id, Map<String, Object?> json, {bool remote = false}) {
    final kindName = json['kind'];
    final kind = ArFitKind.values.where((k) => k.name == kindName).firstOrNull;
    if (kind == null) throw FormatException('$id: kind must be "hair" or "beard"');
    final asset = json['asset'];
    if (!remote && (asset is! String || !asset.startsWith('assets/models/') || !asset.endsWith('.glb'))) {
      throw FormatException('$id: asset must be a bundled .glb under assets/models/');
    }
    double num_(String key, double def, double lo, double hi) {
      final v = json[key];
      if (v == null) return def;
      if (v is! num || !v.isFinite || v < lo || v > hi) throw FormatException('$id: $key must be between $lo and $hi');
      return v.toDouble();
    }

    final occ = <ArOccluder>[];
    final rawOcc = json['occluders'];
    if (rawOcc != null) {
      if (rawOcc is! List) throw FormatException('$id: occluders must be a list');
      for (final o in rawOcc) {
        if (o is! Map) throw FormatException('$id: an occluder must be an object');
        final radii = _vec3(o['radiiM'], '$id: radiiM');
        if (radii.any((r) => r <= 0.001 || r >= 1)) throw FormatException('$id: radiiM out of range');
        occ.add(ArOccluder(
          centerM: _vec3(o['centerM'], '$id: centerM'),
          radiiM: radii,
          minYM: (o['minYM'] as num?)?.toDouble() ?? -1,
          scale: (o['scale'] as num?)?.toDouble() ?? 0.985,
        ));
      }
    }
    return ArFitProfile(
      id: id,
      kind: kind,
      assetPath: remote ? null : asset as String,
      offsetCm: _vec3(json['offsetCm'], '$id: offsetCm'),
      modelScale: num_('modelScale', 1, 0.2, 5),
      adaptWidth: json['adaptWidth'] as bool? ?? true,
      adaptChin: json['adaptChin'] as bool? ?? kind == ArFitKind.beard,
      chinModelYCm: num_('chinModelYCm', -11.8, -40, 0),
      adaptRange: num_('adaptRange', 0.10, 0, 0.3),
      jawMorph: json['jawMorph'] as String?,
      jawGain: num_('jawGain', 1.2, 0, 4),
      occluders: occ,
    );
  }
}

/// All fit profiles of `fit.json`, by model id.
class ArFitProfiles {
  const ArFitProfiles(this.byId);

  final Map<String, ArFitProfile> byId;

  ArFitProfile? operator [](String id) => byId[id];

  static ArFitProfiles parse(Map<String, Object?> json) {
    if (json['schema'] != 1) throw const FormatException('fit.json: unsupported schema');
    final models = json['models'];
    if (models is! Map) throw const FormatException('fit.json: models missing');
    return ArFitProfiles({
      for (final e in models.entries) e.key as String: ArFitProfile.fromJson(e.key as String, (e.value as Map).cast<String, Object?>()),
    });
  }
}
