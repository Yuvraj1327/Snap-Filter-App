import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../models/filter_models.dart';

/// Reads the filter catalog from FastAPI. Only active filters in active
/// categories are ever returned by the backend, so nothing is filtered client-side
/// except to drop malformed items.
///
/// Lists are cached in memory for [cacheTtl]. It is shorter than the signed
/// thumbnail URL lifetime (default 1 h) so cached URLs are still valid.
class FilterRepository {
  FilterRepository(
    this._api, {
    this.cacheTtl = const Duration(minutes: 45),
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final ApiClient _api;
  final Duration cacheTtl;
  final DateTime Function() _now;

  /// The backend caps `page_size` at 100; 150+ filters just need more pages.
  static const pageSize = 100;

  List<FilterCategory>? _categories;
  DateTime? _categoriesAt;
  final _filters = <String, ({List<FilterSummary> items, DateTime at})>{};
  List<FilterSummary>? _featured;
  DateTime? _featuredAt;

  bool _fresh(DateTime? at) => at != null && _now().difference(at) < cacheTtl;

  Future<List<FilterCategory>> categories({bool refresh = false}) async {
    if (!refresh && _categories != null && _fresh(_categoriesAt)) return _categories!;
    final items = await _allPages('/categories', FilterCategory.fromJson);
    items.sort((a, b) => a.sortOrder != b.sortOrder
        ? a.sortOrder.compareTo(b.sortOrder)
        : a.name.compareTo(b.name));
    _categories = items;
    _categoriesAt = _now();
    return items;
  }

  /// All available filters, or just one category's.
  Future<List<FilterSummary>> filters({String? categoryId, bool refresh = false}) async {
    final key = categoryId ?? '*';
    final cached = _filters[key];
    if (!refresh && cached != null && _fresh(cached.at)) return cached.items;
    // Custom 3D models are listed apart (see [customFilters]): they are not pictures and not Lenses, so the 2D and Snap lists
    // must never contain them.
    final items = [
      for (final f in await _allPages('/filters', FilterSummary.fromJson, query: {'category_id': ?categoryId}))
        if (!f.isCustom3d) f,
    ];
    _filters[key] = (items: items, at: _now());
    return items;
  }

  List<FilterSummary>? _custom;
  DateTime? _customAt;

  /// The published custom 3D filters (hairstyles and beards rendered on the device). Only ones with usable model metadata.
  Future<List<FilterSummary>> customFilters({bool refresh = false}) async {
    final cached = _custom;
    if (!refresh && cached != null && _fresh(_customAt)) return cached;
    final items = [
      for (final f in await _allPages('/filters', FilterSummary.fromJson, query: {'provider': 'custom_3d'}))
        if (f.isCustom3d && f.model != null) f,
    ];
    _custom = items;
    _customAt = _now();
    return items;
  }

  /// The filters the admin highlighted ("featured"), in the admin's order. Short list, one request.
  Future<List<FilterSummary>> featured({bool refresh = false}) async {
    final cached = _featured;
    if (!refresh && cached != null && _fresh(_featuredAt)) return cached;
    final raw = await _api.getJsonList('/filters/featured');
    final items = <FilterSummary>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        try {
          final f = FilterSummary.fromJson(item);
          if (!f.isCustom3d) items.add(f);
        } on Object {
          // Skip a malformed item rather than failing the whole list.
        }
      }
    }
    _featured = items;
    _featuredAt = _now();
    return items;
  }

  /// Signed URL + version for a filter's AR asset. A 404 means the filter was
  /// disabled or removed since the list was loaded.
  Future<FilterAssetAccess> assetAccess(String filterId) async =>
      FilterAssetAccess.fromJson(await _api.getJson('/filters/$filterId/asset'));

  /// Forget cached lists (e.g. after a 404 for a disabled filter).
  void invalidate() {
    _categories = null;
    _categoriesAt = null;
    _filters.clear();
    _featured = null;
    _featuredAt = null;
    _custom = null;
    _customAt = null;
  }

  Future<List<T>> _allPages<T>(
    String path,
    T Function(Map<String, dynamic>) parse, {
    Map<String, dynamic>? query,
  }) async {
    final all = <T>[];
    var received = 0;
    var page = 1;
    while (true) {
      final body = await _api.getJson(
        path,
        query: {...?query, 'page': page, 'page_size': pageSize},
      );
      final items = body['items'];
      final total = (body['total'] as num?)?.toInt();
      if (items is! List || total == null) throw const AppException.unknown();
      received += items.length;
      for (final raw in items) {
        if (raw is Map<String, dynamic>) {
          try {
            all.add(parse(raw));
          } on Object {
            // Skip a malformed item rather than failing the whole list.
          }
        }
      }
      if (received >= total || items.isEmpty) break;
      page++;
      if (page > 50) break; // safety net
    }
    return all;
  }
}
