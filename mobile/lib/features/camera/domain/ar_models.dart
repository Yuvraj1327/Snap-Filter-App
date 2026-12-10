/// A filter that an [ArEngine] can apply. The concrete asset format is
/// decided together with the AR SDK; until then nothing implements loading.
class ArFilter {
  const ArFilter({
    required this.id,
    required this.name,
    this.categoryId,
    this.thumbnailUrl,
  });

  /// The filter's database id (UUID): the one unique identifier everywhere.
  final String id;
  final String name;
  final String? categoryId;
  final String? thumbnailUrl;
}

/// What the active AR engine can really do. The UI and reports must use this
/// instead of assuming features exist.
class ArCapabilities {
  const ArCapabilities({
    required this.engineName,
    required this.faceLandmarks2d,
    required this.faceMesh3d,
    required this.customFilters,
    required this.rendersFilters,
    required this.compositesCapture,
    required this.multiFace,
    this.note,
  });

  final String engineName;

  /// 2D landmarks / contours / head pose.
  final bool faceLandmarks2d;

  /// Dense 3D face mesh (needed for realistic masks and 3D lenses).
  final bool faceMesh3d;

  /// Can load custom filter assets.
  final bool customFilters;

  /// Can draw filters on the camera image.
  final bool rendersFilters;

  /// Can produce a still photo with the filter baked in (what saving needs).
  final bool compositesCapture;

  final bool multiFace;
  final String? note;
}

/// Thrown when an operation needs a capability the engine lacks.
class ArEngineUnavailable implements Exception {
  const ArEngineUnavailable(this.message);

  final String message;

  @override
  String toString() => 'ArEngineUnavailable: $message';
}
