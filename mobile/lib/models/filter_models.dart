import '../features/camera/domain/filter_placement.dart';

/// Models for the customer catalog APIs (`/api/v1/categories`, `/api/v1/filters`).
/// Field names follow the backend schemas in `backend/app/schemas/catalog.py`.
class FilterCategory {
  const FilterCategory({
    required this.id,
    required this.name,
    required this.description,
    required this.sortOrder,
    required this.filterCount,
  });

  factory FilterCategory.fromJson(Map<String, dynamic> json) => FilterCategory(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
        filterCount: (json['filter_count'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String name;
  final String? description;
  final int sortOrder;
  final int filterCount;
}

/// One filter as listed to customers (active filter in an active category).
class FilterSummary {
  const FilterSummary({
    required this.id,
    required this.name,
    required this.description,
    required this.categoryId,
    required this.categoryName,
    required this.thumbnailUrl,
    required this.sortOrder,
    required this.updatedAt,
    this.thumbnailAsset,
    this.placement,
    this.provider = 'overlay_2d',
    this.lensId,
    this.lensGroupId,
    this.kind,
    this.model,
  });

  factory FilterSummary.fromJson(Map<String, dynamic> json) => FilterSummary(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        categoryId: json['category_id'] as String,
        categoryName: json['category_name'] as String? ?? '',
        thumbnailUrl: json['thumbnail_url'] as String?,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
        // Unusable metadata becomes null: the filter then uses the built-in layout.
        placement: FilterPlacement.tryParse(json['placement']),
        provider: _knownProvider(json['provider']),
        lensId: json['lens_id'] as String?,
        lensGroupId: json['lens_group_id'] as String?,
        kind: json['kind'] as String?,
        model: CustomModelInfo.tryParse(json['model']),
      );

  /// Which engine applies the filter: `overlay_2d` (the 2D picture engine), `snap_lens` (a Camera Kit Lens) or
  /// `model_3d` (an original 3D look published as a Camera Kit Lens). An unknown value counts as 2D.
  static String _knownProvider(Object? raw) =>
      raw is String && const {'overlay_2d', 'snap_lens', 'model_3d', 'custom_3d'}.contains(raw) ? raw : 'overlay_2d';

  final String id;
  final String name;
  final String? description;
  final String categoryId;
  final String categoryName;

  /// Short-lived signed URL; null when the filter has no thumbnail.
  final String? thumbnailUrl;
  final int sortOrder;
  final DateTime? updatedAt;

  /// Flutter asset key of a thumbnail bundled with the app (the filters that ship inside it); when set it is
  /// shown instead of [thumbnailUrl].
  final String? thumbnailAsset;

  /// Automatic alignment metadata from the backend; null for filters without it.
  final FilterPlacement? placement;

  /// See [FilterSummary.fromJson]: `overlay_2d`, `snap_lens` or `model_3d`.
  final String provider;

  /// Camera Kit Lens and Lens Group ids (snap_lens / model_3d filters only).
  final String? lensId;
  final String? lensGroupId;

  /// `hair` / `beard` when the backend analysed or classified the filter, else null.
  final String? kind;

  /// `custom_3d` filters only: what the app needs to download, verify and fit the GLB (null when absent or unusable).
  final CustomModelInfo? model;

  /// A Camera Kit Lens that can be applied (both ids known).
  bool get isLens => provider != 'overlay_2d' && lensId != null && lensGroupId != null;

  /// A GLB model rendered on the device by the custom 3D engine. It has no Lens and is never a 2D picture, so the 2D camera strip,
  /// Trending and the Snap lists must not show it as one.
  bool get isCustom3d => provider == 'custom_3d';
}

/// The customer-safe part of a custom 3D model (`model` of `GET /filters`): enough to download it once, verify it and fit it.
class CustomModelInfo {
  const CustomModelInfo({required this.sha256, required this.bytes, required this.fit, this.triangles});

  /// Null (not an exception) for anything unusable, so one bad record never breaks the list.
  static CustomModelInfo? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final sha = raw['sha256'];
    final bytes = raw['bytes'];
    final fit = raw['fit'];
    if (sha is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) return null;
    if (bytes is! num || bytes <= 0 || bytes > 64 * 1024 * 1024) return null;
    if (fit is! Map) return null;
    return CustomModelInfo(
      sha256: sha,
      bytes: bytes.toInt(),
      fit: fit.cast<String, Object?>(),
      triangles: (raw['triangles'] as num?)?.toInt(),
    );
  }

  /// SHA-256 (lower-case hex) of the stored GLB: the download is verified against it.
  final String sha256;
  final int bytes;
  final int? triangles;

  /// The automatically derived fitting profile (offsets, scale, occluders, jaw morph...), as measured by the backend.
  final Map<String, Object?> fit;
}

/// Signed access to a filter's AR asset (`GET /filters/{id}/asset`).
class FilterAssetAccess {
  const FilterAssetAccess({
    required this.filterId,
    required this.url,
    required this.expiresIn,
    required this.version,
  });

  factory FilterAssetAccess.fromJson(Map<String, dynamic> json) => FilterAssetAccess(
        filterId: json['filter_id'] as String,
        url: json['url'] as String,
        expiresIn: (json['expires_in'] as num?)?.toInt() ?? 0,
        version: json['version'] as String,
      );

  final String filterId;
  final String url;
  final int expiresIn;

  /// Changes whenever the filter changes: the local cache key.
  final String version;
}
