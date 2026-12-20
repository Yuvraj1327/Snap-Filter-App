import '../../camera/domain/ar_models.dart';

/// Where a filter comes from and therefore which engine applies it. The sources stay separate internally
/// (different assets, different camera engine); only the Explore screen presents them together.
enum FilterSource {
  /// A transparent PNG/WebP drawn by the app's own 2D overlay engine (admin-uploaded or bundled).
  overlay2d,

  /// A Lens made by Snap or by anyone else, loaded from a Lens Group and run by Camera Kit.
  snapAr,

  /// An original 3D hairstyle/beard that has been published as a Lens. Runs on Camera Kit too: a raw 3D model
  /// is never handed to it.
  ar3d;

  /// Camera Kit owns the camera for this source; the 2D overlay engine does not.
  bool get usesCameraKit => this != overlay2d;
}

/// The Explore chips (besides "All"). A look sits in at most one; one that fits none (a 2D "Colours" filter, say)
/// is only listed under All.
enum LookCategory { hairstyles, beards, snapLenses }

/// One entry of the Explore library, whatever its source. Everything the camera needs to apply it is in
/// [arFilter]; the id is unique across sources (a 2D filter id and a Lens id can never collide).
class ExploreFilter {
  const ExploreFilter({
    required this.key,
    required this.name,
    required this.source,
    required this.category,
    required this.categoryName,
    required this.arFilter,
    this.thumbnailUrl,
    this.thumbnailAsset,
    this.summaryId,
  });

  /// `2d:<filter id>` or `lens:<group id>:<lens id>`.
  final String key;
  final String name;
  final FilterSource source;
  final LookCategory? category;

  /// What the card shows under the name (e.g. "Hairstyles", "Beards", "Snap Lenses").
  final String categoryName;
  final String? thumbnailUrl;
  final String? thumbnailAsset;

  /// What the engine applies: for a Lens `id` = Lens id and `categoryId` = Lens Group id.
  final ArFilter arFilter;

  /// The catalogue filter id (favourites key) for filters that come from the filter list; null for live Lenses.
  final String? summaryId;

  /// Text the search box matches against.
  String get searchText => '$name $categoryName ${source.label}'.toLowerCase();
}

extension FilterSourceLabel on FilterSource {
  /// The badge text. Not localised on purpose: they are product names.
  String get label => switch (this) {
        FilterSource.overlay2d => '2D Filter',
        FilterSource.snapAr => 'Snap AR',
        FilterSource.ar3d => '3D AR',
      };
}

/// What the camera should do when it opens from "Try On".
class TryOnRequest {
  const TryOnRequest({required this.filter, required this.source});

  final ArFilter filter;
  final FilterSource source;
}

/// Search + chip filtering of the library (pure, so it is unit-tested). An empty query matches everything;
/// every word of the query has to appear.
List<ExploreFilter> filterExplore(List<ExploreFilter> items, {String query = '', LookCategory? category}) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return [
    for (final f in items)
      if ((category == null || f.category == category) && words.every(f.searchText.contains)) f,
  ];
}
