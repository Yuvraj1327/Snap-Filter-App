import 'filter_placement.dart';

/// A filter that an [ArEngine] can apply. The asset format belongs to the engine
/// (the 2D overlay engine reads transparent PNG/WebP pictures).
class ArFilter {
  const ArFilter({
    required this.id,
    required this.name,
    this.categoryId,
    this.categoryName,
    this.thumbnailUrl,
    this.fit,
    this.placement,
  });

  /// The filter's database id (UUID): the one unique identifier everywhere.
  final String id;
  final String name;
  final String? categoryId;

  /// Used to decide where on the face the filter sits (see `overlayAnchorFor`).
  final String? categoryName;
  final String? thumbnailUrl;

  /// How the picture is laid out on the face when it does not follow the default template
  /// (e.g. long hair that hangs below the forehead). Null = the engine's default.
  final OverlayFit? fit;

  /// Automatically generated alignment metadata (landmark-based placement, head rotation, jaw fitting).
  /// Null for filters without it (the bundled ones): the engine then uses the built-in layout [fit].
  final FilterPlacement? placement;
}

/// Per-filter layout of a 2D overlay picture, in multiples of the face box. Both values are optional;
/// what they mean depends on where the filter sits:
/// * hair: [widthScale] x face width (default 1.5); [edge] = where the picture's bottom edge sits,
///   as a fraction of the face height below the top of the face box (default 0.32, the forehead).
/// * beard: [widthScale] x face width (default 1.1); [edge] = where the picture's top edge sits,
///   as a fraction of the face height below the nose base (default 0.03).
class OverlayFit {
  const OverlayFit({this.widthScale, this.edge});

  final double? widthScale;
  final double? edge;

  @override
  bool operator ==(Object other) =>
      other is OverlayFit && other.widthScale == widthScale && other.edge == edge;

  @override
  int get hashCode => Object.hash(widthScale, edge);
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
