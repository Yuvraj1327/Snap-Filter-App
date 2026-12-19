import '../../../models/filter_models.dart';
import '../../camera/data/filter_asset_loader.dart';
import '../../camera/domain/ar_models.dart';

/// Ids of the two categories the bundled filters are listed under.
const bundledHairstylesCategoryId = 'bundled-hairstyles';
const bundledBeardsCategoryId = 'bundled-beards';
const bundledHairstylesCategoryName = 'Hairstyles';
const bundledBeardsCategoryName = 'Beards';

/// A filter that ships inside the app: an original 2D vector-prototype picture (WebP with transparency)
/// drawn by the overlay engine. It needs no network and no licence.
class BundledFilter {
  const BundledFilter({
    required this.slug,
    required this.name,
    required this.isBeard,
    this.fit,
  });

  /// File stem of the overlay and the thumbnail.
  final String slug;
  final String name;
  final bool isBeard;

  /// Placement override for pictures drawn on a different template (the long hairstyles).
  final OverlayFit? fit;

  String get id => 'bundled-$slug';
  String get categoryId => isBeard ? bundledBeardsCategoryId : bundledHairstylesCategoryId;
  String get categoryName => isBeard ? bundledBeardsCategoryName : bundledHairstylesCategoryName;
  String get assetPath => 'assets/filters/${isBeard ? 'beards' : 'hairstyles'}/$slug.webp';
  String get thumbnailAssetPath => 'assets/filters/thumbs/$slug.webp';

  /// What the filter list shows.
  FilterSummary toSummary({int sortOrder = 0}) => FilterSummary(
        id: id,
        name: name,
        description: null,
        categoryId: categoryId,
        categoryName: categoryName,
        thumbnailUrl: null,
        thumbnailAsset: thumbnailAssetPath,
        sortOrder: sortOrder,
        updatedAt: null,
      );

  /// What the camera applies.
  ArFilter toArFilter() => ArFilter(
        id: id,
        name: name,
        categoryId: categoryId,
        categoryName: categoryName,
        fit: fit,
      );
}

/// The 15 filters: 10 hairstyles, then 5 beards.
const List<BundledFilter> bundledFilters = [
  BundledFilter(slug: 'classic_short', name: 'Classic Short', isBeard: false),
  BundledFilter(slug: 'textured_crop', name: 'Textured Crop', isBeard: false),
  BundledFilter(slug: 'side_part', name: 'Side Part', isBeard: false),
  BundledFilter(slug: 'modern_quiff', name: 'Modern Quiff', isBeard: false),
  BundledFilter(slug: 'pompadour', name: 'Pompadour', isBeard: false),
  BundledFilter(slug: 'undercut', name: 'Undercut', isBeard: false),
  BundledFilter(slug: 'slick_back', name: 'Slick Back', isBeard: false),
  BundledFilter(slug: 'curly_top', name: 'Curly Top', isBeard: false),
  BundledFilter(slug: 'wavy_medium', name: 'Wavy Medium', isBeard: false, fit: OverlayFit(edge: 0.62)),
  BundledFilter(slug: 'long_layered', name: 'Long Layered', isBeard: false, fit: OverlayFit(edge: 1.12)),
  BundledFilter(slug: 'light_stubble', name: 'Light Stubble', isBeard: true),
  BundledFilter(slug: 'short_boxed_beard', name: 'Short Boxed Beard', isBeard: true),
  BundledFilter(slug: 'full_beard', name: 'Full Beard', isBeard: true),
  BundledFilter(slug: 'goatee', name: 'Goatee', isBeard: true),
  BundledFilter(slug: 'mustache', name: 'Mustache', isBeard: true),
];

/// The two bundled categories, in display order.
List<FilterCategory> bundledCategories(List<BundledFilter> filters) {
  final hair = filters.where((f) => !f.isBeard).length;
  final beards = filters.where((f) => f.isBeard).length;
  return [
    if (hair > 0)
      FilterCategory(
        id: bundledHairstylesCategoryId,
        name: bundledHairstylesCategoryName,
        description: null,
        sortOrder: -2,
        filterCount: hair,
      ),
    if (beards > 0)
      FilterCategory(
        id: bundledBeardsCategoryId,
        name: bundledBeardsCategoryName,
        description: null,
        sortOrder: -1,
        filterCount: beards,
      ),
  ];
}

/// Serves the bundled filters' pictures straight from the app bundle and hands every other filter to
/// [fallback] (the API loader), so bundled filters work offline.
class BundledFilterAssetLoader implements FilterAssetLoader {
  BundledFilterAssetLoader(this._bundled, this._fallback);

  final List<BundledFilter> _bundled;
  final FilterAssetLoader _fallback;

  @override
  Future<String> assetPathFor(ArFilter filter) {
    for (final b in _bundled) {
      if (b.id == filter.id) return Future.value('$bundledFilterAssetPrefix${b.assetPath}');
    }
    return _fallback.assetPathFor(filter);
  }
}
