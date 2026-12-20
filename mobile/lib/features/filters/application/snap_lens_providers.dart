import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/filter_models.dart';
import '../../camera/application/camera_controller.dart';
import '../../camera/data/camera_kit_bridge.dart';
import '../data/snap_lens_cache.dart';
import '../domain/explore_filter.dart';

/// Name of the category the Snap Lenses are listed under.
const snapLensesCategoryName = 'Snap Lenses';

/// Categories of the new original hairstyle and beard Lenses (their own Lens Group). Lenses are sorted into
/// them by name, see [snapLensCategoryName]; every other Lens (the Snap demo Lenses) stays under
/// [snapLensesCategoryName].
const snapHairstylesCategoryName = 'Hairstyles';
const snapBeardsCategoryName = 'Beards';

final _beardWords = RegExp(r'beard|stubble|goatee|m[ou]u?stache|sideburn|soul\s?patch', caseSensitive: false);
final _hairWords = RegExp(
  r'hair|classic short|textured crop|side part|modern quiff|curly top|quiff|pompadour|undercut|mohawk|fringe|pony ?tail|\bbun\b|\bbob\b',
  caseSensitive: false,
);

/// Hairstyle / beard by name or category text, or null when it is neither (Snap's API has no category).
LookCategory? lookCategoryForText(String text) {
  if (_beardWords.hasMatch(text)) return LookCategory.beards;
  if (_hairWords.hasMatch(text)) return LookCategory.hairstyles;
  return null;
}

/// Which filter-strip category a Lens belongs to, decided by its name.
String snapLensCategoryName(String lensName) => switch (lookCategoryForText(lensName)) {
      LookCategory.beards => snapBeardsCategoryName,
      LookCategory.hairstyles => snapHairstylesCategoryName,
      _ => snapLensesCategoryName,
    };

/// The Lenses the camera loaded last time, for Explore (which cannot open a Camera Kit session itself).
/// Overridden in `main()` with the persistent store.
final snapLensCacheProvider = Provider<SnapLensCache>((ref) => InMemorySnapLensCache());

/// Selected category chip of the Lens strip (a category name); null = all.
class SelectedLensCategory extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? name) => state = name;
}

final selectedLensCategoryProvider = NotifierProvider<SelectedLensCategory, String?>(SelectedLensCategory.new);

/// The category names present in the Lens list, in display order. Fewer than two means no chips are needed.
final snapLensCategoriesProvider = Provider.autoDispose<List<String>>((ref) {
  final lenses = ref.watch(snapLensFilterListProvider).value ?? const <FilterSummary>[];
  final present = {for (final l in lenses) l.categoryName};
  return [
    for (final name in [snapHairstylesCategoryName, snapBeardsCategoryName, snapLensesCategoryName])
      if (present.contains(name)) name,
  ];
});

/// The Lenses of the selected category chip (all of them when none is selected).
final visibleSnapLensesProvider = Provider.autoDispose<AsyncValue<List<FilterSummary>>>((ref) {
  final selected = ref.watch(selectedLensCategoryProvider);
  return ref.watch(snapLensFilterListProvider).whenData(
        (all) => selected == null ? all : [for (final l in all) if (l.categoryName == selected) l],
      );
});

/// The Lenses of the configured Lens Groups, as the camera's filter strip lists them. Only read while
/// Camera Kit is the active engine (its session lives in the preview, which the open browser implies).
/// Each summary carries the Lens id as [FilterSummary.id] and its Lens Group id as `categoryId`, which is
/// what `CameraKitArEngine.applyFilter` needs.
final snapLensFilterListProvider = FutureProvider.autoDispose<List<FilterSummary>>((ref) async {
  final engine = ref.watch(cameraKitEngineProvider);
  final lenses = await engine.lenses();
  if (lenses.isNotEmpty) {
    // Remember them for Explore; a failure to save must never break the camera.
    unawaited(ref.read(snapLensCacheProvider).write(lenses).catchError((Object _) {}));
  }
  return [for (var i = 0; i < lenses.length; i++) snapLensSummary(lenses[i], i)];
});

FilterSummary snapLensSummary(SnapLens lens, int index) => FilterSummary(
      id: lens.id,
      name: lens.name,
      description: null,
      categoryId: lens.groupId,
      categoryName: snapLensCategoryName(lens.name),
      thumbnailUrl: lens.iconUrl,
      sortOrder: index,
      updatedAt: null,
    );
