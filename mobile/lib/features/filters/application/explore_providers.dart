import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/filter_models.dart';
import '../../camera/application/camera_controller.dart';
import '../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../custom_ar/prototype/domain/custom_ar_catalog.dart';
import '../../camera/data/camera_kit_bridge.dart';
import '../../camera/domain/ar_models.dart';
import '../../custom_ar/renderer/domain/ar_fit_profile.dart' show ArFitKind;
import '../data/bundled_filters.dart';
import '../domain/explore_filter.dart';
import 'filter_providers.dart';
import 'snap_lens_providers.dart';

/// Whether Snap Camera Kit can run on this device with this build (configured token, Android). Snap and 3D
/// Lenses are only offered when it can, so every card in Explore is something that works.
final cameraKitAvailableProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    return (await ref.watch(cameraKitBridgeProvider).availability()).available;
  } on Object {
    return false;
  }
});

/// Whether the custom 3D engine (MediaPipe + Filament) can run on this device. 3D filters are only offered when it can, like Snap
/// ones, so every card in Explore is something that works.
final customArAvailableProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    return await ref.watch(customArCameraServiceProvider).isAvailable();
  } on Object {
    return false;
  }
});

/// The unified Explore library: bundled and admin-uploaded 2D filters, published Lens filters from the catalogue
/// (Snap Lenses and 3D Lenses) and the Snap Lenses the camera has seen. Only published filters are in it: the
/// backend lists active ones only, so unpublished 3D models never reach the app. Sources stay separate: each
/// entry carries the exact [ArFilter] and [FilterSource] the camera needs.
final exploreFiltersProvider = FutureProvider.autoDispose<List<ExploreFilter>>((ref) async {
  final revision = ref.watch(filtersRevisionProvider);
  final bundled = ref.watch(bundledFiltersProvider);
  final kitAvailable = await ref.watch(cameraKitAvailableProvider.future);
  final cached = ref.watch(snapLensCacheProvider).read();
  final customAvailable = await ref.watch(customArAvailableProvider.future);
  final custom = customAvailable ? (await ref.watch(customArLibraryProvider.future)).all : const <CustomArFilterSpec>[];

  var remote = const <FilterSummary>[];
  try {
    remote = await ref.watch(filterRepositoryProvider).filters(refresh: revision > 0);
  } on Object {
    // Offline: the bundled filters (and remembered Lenses) still work, so only fail when there is nothing at all.
    if (bundled.isEmpty && cached.isEmpty) rethrow;
  }
  return buildExploreLibrary(bundled: bundled, remote: remote, cachedLenses: cached, kitAvailable: kitAvailable, custom: custom);
});

/// Pure assembly of the library (unit-tested).
List<ExploreFilter> buildExploreLibrary({
  required List<BundledFilter> bundled,
  required List<FilterSummary> remote,
  required List<SnapLens> cachedLenses,
  required bool kitAvailable,
  List<CustomArFilterSpec> custom = const [],
}) {
  final out = <ExploreFilter>[];
  final seenLenses = <String>{};

  // Real 3D models first: they are the app's main feature. [custom] is empty when the custom engine cannot run here.
  for (final c in custom) {
    out.add(ExploreFilter(
      key: '3d:${c.modelId}',
      name: c.name,
      source: FilterSource.custom3d,
      category: c.kind == ArFitKind.beard ? LookCategory.beards : LookCategory.hairstyles,
      categoryName: c.categoryName,
      thumbnailUrl: c.thumbnailUrl,
      thumbnailAsset: c.thumbnailAsset,
      arFilter: c.toArFilter(),
      summaryId: c.summaryId,
    ));
  }

  for (final b in bundled) {
    out.add(ExploreFilter(
      key: '2d:${b.id}',
      name: b.name,
      source: FilterSource.overlay2d,
      category: b.isBeard ? LookCategory.beards : LookCategory.hairstyles,
      categoryName: b.categoryName,
      thumbnailAsset: b.thumbnailAssetPath,
      arFilter: b.toArFilter(),
      summaryId: b.id,
    ));
  }

  for (final f in remote) {
    if (f.isCustom3d) continue; // listed above from the custom library
    final category = switch (f.kind) {
          'hair' => LookCategory.hairstyles,
          'beard' => LookCategory.beards,
          _ => lookCategoryForText('${f.categoryName} ${f.name}'),
        } ??
        (f.provider == 'overlay_2d' ? null : LookCategory.snapLenses);
    if (f.provider == 'overlay_2d') {
      out.add(ExploreFilter(
        key: '2d:${f.id}',
        name: f.name,
        source: FilterSource.overlay2d,
        category: category,
        categoryName: f.categoryName,
        thumbnailUrl: f.thumbnailUrl,
        thumbnailAsset: f.thumbnailAsset,
        arFilter: ArFilter(
          id: f.id,
          name: f.name,
          categoryId: f.categoryId,
          categoryName: f.categoryName,
          thumbnailUrl: f.thumbnailUrl,
          placement: f.placement, // the automatic alignment the 2D engine uses
        ),
        summaryId: f.id,
      ));
    } else if (f.isLens && kitAvailable) {
      // A published Lens (Snap's or our 3D one). Camera Kit gets the Lens id and Lens Group id; never a model file.
      seenLenses.add('${f.lensGroupId}:${f.lensId}');
      out.add(ExploreFilter(
        key: 'lens:${f.lensGroupId}:${f.lensId}',
        name: f.name,
        source: f.provider == 'model_3d' ? FilterSource.ar3d : FilterSource.snapAr,
        category: category,
        categoryName: f.categoryName,
        thumbnailUrl: f.thumbnailUrl,
        arFilter: ArFilter(
          id: f.lensId!,
          name: f.name,
          categoryId: f.lensGroupId,
          categoryName: f.categoryName,
          thumbnailUrl: f.thumbnailUrl,
        ),
        summaryId: f.id,
      ));
    }
  }

  if (kitAvailable) {
    for (final l in cachedLenses) {
      if (!seenLenses.add('${l.groupId}:${l.id}')) continue; // the catalogue entry wins over the remembered one
      final category = lookCategoryForText(l.name) ?? LookCategory.snapLenses;
      out.add(ExploreFilter(
        key: 'lens:${l.groupId}:${l.id}',
        name: l.name,
        source: FilterSource.snapAr,
        category: category,
        categoryName: switch (category) {
          LookCategory.hairstyles => snapHairstylesCategoryName,
          LookCategory.beards => snapBeardsCategoryName,
          LookCategory.snapLenses => snapLensesCategoryName,
        },
        thumbnailUrl: l.iconUrl,
        arFilter: ArFilter(id: l.id, name: l.name, categoryId: l.groupId, categoryName: snapLensesCategoryName, thumbnailUrl: l.iconUrl),
      ));
    }
  }
  return out;
}
