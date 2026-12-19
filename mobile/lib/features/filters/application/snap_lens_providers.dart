import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/filter_models.dart';
import '../../camera/application/camera_controller.dart';
import '../../camera/data/camera_kit_bridge.dart';

/// Name of the category the Snap Lenses are listed under.
const snapLensesCategoryName = 'Snap Lenses';

/// The Lenses of the configured Lens Groups, as the camera's filter strip lists them. Only read while
/// Camera Kit is the active engine (its session lives in the preview, which the open browser implies).
/// Each summary carries the Lens id as [FilterSummary.id] and its Lens Group id as `categoryId`, which is
/// what `CameraKitArEngine.applyFilter` needs.
final snapLensFilterListProvider = FutureProvider.autoDispose<List<FilterSummary>>((ref) async {
  final engine = ref.watch(cameraKitEngineProvider);
  final lenses = await engine.lenses();
  return [for (var i = 0; i < lenses.length; i++) snapLensSummary(lenses[i], i)];
});

FilterSummary snapLensSummary(SnapLens lens, int index) => FilterSummary(
      id: lens.id,
      name: lens.name,
      description: null,
      categoryId: lens.groupId,
      categoryName: snapLensesCategoryName,
      thumbnailUrl: lens.iconUrl,
      sortOrder: index,
      updatedAt: null,
    );
