import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/providers/providers.dart';
import '../../../models/filter_models.dart';
import '../data/bundled_filters.dart';
import '../data/filter_asset_cache.dart';
import '../data/filter_repository.dart';

final filterRepositoryProvider = Provider<FilterRepository>(
  (ref) => FilterRepository(ref.watch(apiClientProvider)),
);

/// Cache for downloaded AR assets (app cache dir, so the OS can reclaim it).
final filterAssetCacheProvider = Provider<FilterAssetCache>((ref) {
  return FilterAssetCache(
    resolveDirectory: () async {
      final base = await getApplicationCacheDirectory();
      return Directory(p.join(base.path, 'filter_assets'));
    },
    download: dioAssetDownload(),
  );
});

/// Bumped to make the browser reload (pull-to-refresh, a filter turned out to be
/// disabled).
class FiltersRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final filtersRevisionProvider =
    NotifierProvider<FiltersRevision, int>(FiltersRevision.new);

final filterCategoriesProvider =
    FutureProvider.autoDispose<List<FilterCategory>>((ref) {
  final revision = ref.watch(filtersRevisionProvider);
  return ref.watch(filterRepositoryProvider).categories(refresh: revision > 0);
});

/// Currently selected category tab; null means "All".
class SelectedCategory extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? id) => state = id;
}

final selectedCategoryProvider =
    NotifierProvider<SelectedCategory, String?>(SelectedCategory.new);

/// Filters for the selected category (or all).
final filterListProvider =
    FutureProvider.autoDispose<List<FilterSummary>>((ref) {
  final revision = ref.watch(filtersRevisionProvider);
  final category = ref.watch(selectedCategoryProvider);
  return ref
      .watch(filterRepositoryProvider)
      .filters(categoryId: category, refresh: revision > 0);
});

/// Every available filter (all categories), cached by the repository. The home screen uses it for
/// the artwork of the collections.
final allFiltersProvider = FutureProvider.autoDispose<List<FilterSummary>>((ref) {
  final revision = ref.watch(filtersRevisionProvider);
  return ref.watch(filterRepositoryProvider).filters(refresh: revision > 0);
});

/// The filters one category contains (null = all), for the Explore / See all screen.
final filtersByCategoryProvider =
    FutureProvider.autoDispose.family<List<FilterSummary>, String?>((ref, categoryId) {
  final revision = ref.watch(filtersRevisionProvider);
  return ref.watch(filterRepositoryProvider).filters(categoryId: categoryId, refresh: revision > 0);
});

/// The admin-featured filters shown as "Trending Looks".
final featuredFiltersProvider = FutureProvider.autoDispose<List<FilterSummary>>((ref) {
  final revision = ref.watch(filtersRevisionProvider);
  return ref.watch(filterRepositoryProvider).featured(refresh: revision > 0);
});

// -- Camera browser: the filters bundled in the app + the ones from the API -----------------------------

/// The filters that ship inside the app (overridable in tests).
final bundledFiltersProvider = Provider<List<BundledFilter>>((ref) => bundledFilters);

/// Chips of the camera's filter browser: the bundled "Hairstyles" and "Beards" first, then the API's
/// categories (skipping ones the bundled chips already stand for). If the API cannot be reached the
/// bundled chips still show, so the browser works offline; with nothing bundled the error is passed on.
final cameraCategoriesProvider = FutureProvider.autoDispose<List<FilterCategory>>((ref) async {
  final revision = ref.watch(filtersRevisionProvider);
  final bundled = bundledCategories(ref.watch(bundledFiltersProvider));
  final repository = ref.watch(filterRepositoryProvider);
  List<FilterCategory> remote;
  try {
    remote = await repository.categories(refresh: revision > 0);
  } on Object {
    if (bundled.isEmpty) rethrow;
    remote = const [];
  }
  final taken = {for (final c in bundled) c.name.toLowerCase()};
  return [...bundled, ...remote.where((c) => !taken.contains(c.name.toLowerCase()))];
});

/// What the camera's strip shows for the selected chip: bundled filters first, then API filters. An API
/// failure only hides the API filters while bundled ones can be shown.
final cameraFilterListProvider = FutureProvider.autoDispose<List<FilterSummary>>((ref) async {
  final revision = ref.watch(filtersRevisionProvider);
  final category = ref.watch(selectedCategoryProvider);
  final bundled = ref.watch(bundledFiltersProvider);
  final repository = ref.watch(filterRepositoryProvider);

  final isBundledCategory = category == bundledHairstylesCategoryId || category == bundledBeardsCategoryId;
  if (category != null && !isBundledCategory) {
    return repository.filters(categoryId: category, refresh: revision > 0); // an API category: API only
  }

  final shown = [for (final b in bundled) if (category == null || b.categoryId == category) b];
  var remote = const <FilterSummary>[];
  try {
    remote = await repository.filters(refresh: revision > 0);
  } on Object {
    if (shown.isEmpty) rethrow;
  }
  if (isBundledCategory) {
    // API filters that belong to a category with the same name as the bundled one.
    final name = shown.isEmpty ? '' : shown.first.categoryName.toLowerCase();
    remote = [for (final f in remote) if (f.categoryName.toLowerCase() == name) f];
  }
  final bundledIds = {for (final b in shown) b.id};
  return [
    for (var i = 0; i < shown.length; i++) shown[i].toSummary(sortOrder: i),
    ...remote.where((f) => !bundledIds.contains(f.id)),
  ];
});
