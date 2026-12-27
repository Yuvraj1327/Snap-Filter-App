import '../../../../models/filter_models.dart';
import '../../../camera/domain/ar_models.dart';
import '../../renderer/domain/ar_fit_profile.dart';

/// The ids of custom 3D filters start with this, so they can never collide with a 2D filter UUID or a Snap Lens id and the
/// camera can tell at a glance which engine owns a filter.
const customArFilterIdPrefix = 'custom3d:';

/// Where a custom filter's GLB comes from.
enum CustomArOrigin {
  /// Shipped inside the app (the essential filters): works offline from the first launch.
  bundled,

  /// Downloaded once from the catalogue (Supabase Storage through the backend), verified, cached on the device.
  remote,
}

/// Where a model sits on the face. A hairstyle, a beard and a moustache are three independent layers, so a complete look can
/// show one of each at the same time. (A moustache model is fitted like a beard, see [CustomArFilterSpec.kind]; it only has a
/// slot of its own so that it can be combined with a beard that has none.)
enum LookSlot { hair, beard, moustache }

/// One filter of the custom 3D engine. Kept apart from the 2D catalogue and from Snap Lenses: it has its own list, its own ids and
/// its own engine.
class CustomArFilterSpec {
  const CustomArFilterSpec({
    required this.modelId,
    required this.name,
    required this.kind,
    this.origin = CustomArOrigin.bundled,
    this.thumbnailAsset,
    this.thumbnailUrl,
    this.summaryId,
    this.model,
    this.sha256,
    this.tags = const [],
    this.slotHint,
    this.includesMoustacheHint,
  });

  /// A downloadable filter from the catalogue API. Null when its metadata is unusable (it is then not offered at all).
  static CustomArFilterSpec? fromSummary(FilterSummary f) {
    final info = f.model;
    if (!f.isCustom3d || info == null) return null;
    final kind = switch (f.kind ?? info.fit['kind']) {
      'hair' => ArFitKind.hair,
      'beard' => ArFitKind.beard,
      _ => null,
    };
    if (kind == null) return null;
    try {
      ArFitProfile.fromJson(f.id, {...info.fit, 'kind': kind.name}, remote: true); // validates the fit; the native side validates again
    } on FormatException {
      return null;
    }
    return CustomArFilterSpec(
      modelId: f.id,
      name: f.name,
      kind: kind,
      origin: CustomArOrigin.remote,
      thumbnailUrl: f.thumbnailUrl,
      summaryId: f.id,
      model: info,
      sha256: info.sha256,
      slotHint: lookSlotFromName(info.fit['slot']),
      includesMoustacheHint: info.fit['includesMoustache'] is bool ? info.fit['includesMoustache'] as bool : null,
    );
  }

  /// A bundled model's slug (`classic_short`, matches `assets/models/3d/fit.json`) or a downloadable one's filter id (a UUID).
  final String modelId;
  final String name;
  final ArFitKind kind;
  final CustomArOrigin origin;

  /// Flutter asset of the thumbnail (bundled models) or its short-lived signed URL (downloadable ones).
  final String? thumbnailAsset;
  final String? thumbnailUrl;

  /// The catalogue filter id (favourites, asset endpoint); null for a model that only exists in the app bundle.
  final String? summaryId;

  /// Downloadable models: size, hash and the measured fit. Null for bundled ones (their profile is in `fit.json`).
  final CustomModelInfo? model;

  /// SHA-256 of the model file (bundled: from `fit.json`; downloadable: from the catalogue). Two specs with the same hash are the
  /// same model.
  final String? sha256;

  /// "short", "curly", "fade", "stubble"... (search / display only).
  final List<String> tags;

  /// Explicit data (`slot` / `includesMoustache` in the model's fit data) that wins over the name-based fallback below. Null =
  /// not stated.
  final LookSlot? slotHint;
  final bool? includesMoustacheHint;

  /// The layer this model occupies: a hairstyle, a beard or a moustache.
  LookSlot get slot {
    if (kind == ArFitKind.hair) return LookSlot.hair;
    final hint = slotHint;
    if (hint == LookSlot.beard || hint == LookSlot.moustache) return hint!;
    return _moustacheOnly.hasMatch('$name $modelId') ? LookSlot.moustache : LookSlot.beard;
  }

  /// A beard model that already carries its own moustache (a full beard, boxed beard, stubble, Van Dyke...). Choosing it together
  /// with a separate moustache would draw two moustaches, so the look never allows both. Always false for hair and moustaches.
  ///
  /// Stated data wins; otherwise a name-based fallback: a beard is assumed to include a moustache (the safe side: no duplicate
  /// geometry) unless it is clearly a chin-only style (goatee, soul patch, chin strap, anchor...).
  bool get includesMoustache {
    if (slot != LookSlot.beard) return false;
    final hint = includesMoustacheHint;
    if (hint != null) return hint;
    final n = '$name $modelId'.toLowerCase();
    if (_withMoustache.hasMatch(n)) return true;
    return !_chinOnly.hasMatch(n);
  }

  static final _moustacheOnly = RegExp(r'mo?u?stache', caseSensitive: false);
  static final _withMoustache = RegExp(r'van[ _-]?dyke|stubble|imperial|garibaldi|full|boxed|corporate|viking|balbo');
  static final _chinOnly = RegExp(r'goatee|soul[ _-]?patch|chin|anchor|circle|spade');

  bool get isBundled => origin == CustomArOrigin.bundled;

  String get filterId => '$customArFilterIdPrefix$modelId';

  /// "Hairstyles" / "Beards": the same words the rest of the app uses for its categories.
  String get categoryName => kind == ArFitKind.hair ? 'Hairstyles' : 'Beards';

  /// The caption under the name (product wording, not localised, like the "2D Filter" / "3D AR" badges).
  String get kindLabel => switch (slot) {
        LookSlot.hair => '3D Hairstyle',
        LookSlot.beard => '3D Beard',
        LookSlot.moustache => '3D Moustache',
      };

  ArFilter toArFilter() => ArFilter(
        id: filterId,
        name: name,
        categoryId: kind.name,
        categoryName: categoryName,
        thumbnailUrl: thumbnailUrl,
      );
}

/// `moustache` -> [LookSlot.moustache]; null for anything that is not a slot name.
LookSlot? lookSlotFromName(Object? name) => LookSlot.values.where((s) => s.name == name).firstOrNull;

/// The two filters of the phase 4 prototype. They are bundled, so they always exist; the full list is [CustomArLibrary].
abstract final class CustomArCatalog {
  static const classicShort = CustomArFilterSpec(modelId: 'classic_short', name: 'Classic Short', kind: ArFitKind.hair, thumbnailAsset: 'assets/models/previews/classic_short.webp');
  static const shortBoxedBeard = CustomArFilterSpec(modelId: 'short_boxed_beard', name: 'Short Boxed Beard', kind: ArFitKind.beard, thumbnailAsset: 'assets/models/previews/short_boxed_beard.webp');

  static const all = [classicShort, shortBoxedBeard];

  /// The spec of a filter id (`custom3d:classic_short`) among the prototype two, or null.
  static CustomArFilterSpec? byFilterId(String? id) {
    if (id == null) return null;
    for (final s in all) {
      if (s.filterId == id) return s;
    }
    return null;
  }

  /// True for any id in the custom namespace (the library, not this list, knows whether the filter exists).
  static bool isCustom(ArFilter? filter) => filter != null && filter.id.startsWith(customArFilterIdPrefix);
}

/// Every custom filter the app currently knows: the bundled essentials plus whatever the catalogue offers, in one lookup. The
/// engine resolves a filter id through it; the Explore screen and the camera strip list it.
class CustomArLibrary {
  const CustomArLibrary(this.all);

  /// Only the two prototype models (what the app knows before `fit.json` and the catalogue have been read).
  static const prototype = CustomArLibrary(CustomArCatalog.all);

  /// Bundled models first, then downloadable ones. A downloadable model whose file is identical (same SHA-256) to a bundled one is
  /// not listed twice: the bundled file is used, so it needs no download at all.
  factory CustomArLibrary.merge({required List<CustomArFilterSpec> bundled, required List<CustomArFilterSpec> remote}) {
    final bundledHashes = {for (final b in bundled) ?b.sha256};
    final seen = <String>{for (final b in bundled) b.filterId};
    return CustomArLibrary([
      ...bundled,
      for (final r in remote)
        if (!bundledHashes.contains(r.sha256) && seen.add(r.filterId)) r,
    ]);
  }

  final List<CustomArFilterSpec> all;

  Iterable<CustomArFilterSpec> get bundled => all.where((s) => s.isBundled);
  Iterable<CustomArFilterSpec> get remote => all.where((s) => !s.isBundled);
  Iterable<CustomArFilterSpec> ofKind(ArFitKind kind) => all.where((s) => s.kind == kind);
  Iterable<CustomArFilterSpec> ofSlot(LookSlot slot) => all.where((s) => s.slot == slot);

  /// The spec for a filter id, or null for anything that is not a known custom filter.
  CustomArFilterSpec? byFilterId(String? id) {
    if (id == null || !id.startsWith(customArFilterIdPrefix)) return null;
    for (final s in all) {
      if (s.filterId == id) return s;
    }
    return null;
  }
}
