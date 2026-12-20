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
      );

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
