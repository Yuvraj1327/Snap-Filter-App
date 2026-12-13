import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/providers/providers.dart';
import '../../../models/filter_models.dart';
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
