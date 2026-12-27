import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../models/filter_models.dart';
import '../../../theme/app_spacing.dart';
import '../../camera/application/camera_controller.dart';
import '../../camera/application/camera_state.dart';
import '../../camera/domain/ar_models.dart';
import '../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../custom_ar/prototype/domain/custom_ar_catalog.dart';
import '../application/filter_providers.dart';
import '../application/snap_lens_providers.dart';
import 'filter_preview_image.dart';

/// A translucent pill (Snapchat style): white with dark text when selected, dark glass with white text otherwise. No checkmark.
Widget _pill({Key? key, required Widget label, required bool selected, required ValueChanged<bool>? onSelected}) => ChoiceChip(
      key: key,
      label: label,
      selected: selected,
      onSelected: onSelected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      backgroundColor: Colors.black38,
      selectedColor: Colors.white,
      side: BorderSide(color: selected ? Colors.white : Colors.white24),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(color: selected ? Colors.black : Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
    );

/// Bottom panel on the camera screen: category chips (horizontal) over a
/// horizontal strip of filter thumbnails. Tapping a thumbnail applies that
/// filter to the live camera at once; the panel stays open so filters can be
/// compared. Only active filters are ever listed (the backend enforces that).
class FilterBrowser extends ConsumerWidget {
  const FilterBrowser({super.key});

  static const double thumbSize = 68;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // With Snap Camera Kit active the strip lists its Lenses (the 2D pictures cannot be drawn by it);
    // otherwise the bundled + API filters of the 2D overlay engine, with their category chips.
    final backend = ref.watch(cameraControllerProvider.select((s) => s.backend));
    final lensMode = backend == CameraBackend.cameraKit;
    final customMode = backend == CameraBackend.custom3d;
    final kitAvailable = ref.watch(cameraControllerProvider.select((s) => s.kitAvailable));
    final customAvailable = ref.watch(cameraControllerProvider.select((s) => s.customAvailable));
    final categories = ref.watch(cameraCategoriesProvider);
    final lensCategories = lensMode ? ref.watch(snapLensCategoriesProvider) : const <String>[];
    final rendersFilters =
        ref.read(cameraControllerProvider.notifier).activeEngine.capabilities.rendersFilters;

    // Snapchat-like: no solid sheet. The camera stays visible; only a soft gradient behind the controls keeps them legible.
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0x8A000000)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!rendersFilters) const _EngineNotice(),
              // Snapchat-style source switch: the camera shows one engine at a time (never both).
              if (kitAvailable || customAvailable)
                _SourceSwitch(backend: backend, kitAvailable: kitAvailable, customAvailable: customAvailable),
              // The custom 3D engine lists its own models (bundled + downloadable); no 2D pictures, no Lenses.
              if (customMode) const _CustomPanel(),
              if (!customMode && !lensMode) ...[
                SizedBox(
                  height: 44,
                  child: categories.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (list) => _CategoryChips(categories: list),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              // Lens mode: Hairstyles / Beards chips, only once the Lens list actually has more than one kind.
              if (!customMode && lensMode && lensCategories.length > 1) ...[
                SizedBox(height: 44, child: _LensCategoryChips(categories: lensCategories)),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (!customMode) SizedBox(height: thumbSize + 28, child: _FilterStrip(lensMode: lensMode)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "2D Filters | Snap AR | 3D": switches which engine runs the camera. A chip is only offered where its engine can run.
class _SourceSwitch extends ConsumerWidget {
  const _SourceSwitch({required this.backend, required this.kitAvailable, required this.customAvailable});

  final CameraBackend backend;
  final bool kitAvailable;
  final bool customAvailable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(cameraControllerProvider.notifier);
    final busy = ref.watch(cameraControllerProvider.select((s) => s.switching || s.capturing));
    Widget chip(String label, bool selected, CameraBackend target, Key key) => Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm),
          child: _pill(
            key: key,
            label: Text(label),
            selected: selected,
            onSelected: busy || selected ? null : (_) => controller.useBackend(target),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 3D AR is the main source, so it comes first. Product wording, like "Snap AR": not translated.
          if (customAvailable)
            chip('3D AR', backend == CameraBackend.custom3d, CameraBackend.custom3d, const Key('camera-source-3d')),
          chip(context.l10n.cameraSource2d, backend == CameraBackend.overlay, CameraBackend.overlay, const Key('camera-source-2d')),
          if (kitAvailable)
            chip(context.l10n.cameraSourceSnap, backend == CameraBackend.cameraKit, CameraBackend.cameraKit, const Key('camera-source-snap')),
        ],
      ),
    );
  }
}

class _EngineNotice extends StatelessWidget {
  const _EngineNotice();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
        child: Row(
          children: [
            const Icon(Icons.info_outline, color: Colors.amber, size: 18),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                context.l10n.filtersEngineNotice,
                key: const Key('engine-notice'),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Colors.white70),
              ),
            ),
          ],
        ),
      );
}

class _CategoryChips extends ConsumerWidget {
  const _CategoryChips({required this.categories});

  final List<FilterCategory> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedCategoryProvider);
    final notifier = ref.read(selectedCategoryProvider.notifier);
    return ListView(
      key: const Key('category-list'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      children: [
        _chip(context.l10n.filtersAll, selected == null, () => notifier.select(null), const Key('category-all')),
        for (final c in categories)
          _chip(c.name, selected == c.id, () => notifier.select(c.id), Key('category-${c.id}')),
      ],
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap, Key key) => Padding(
        padding: const EdgeInsets.only(right: AppSpacing.sm),
        child: _pill(
          key: key,
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
        ),
      );
}

class _LensCategoryChips extends ConsumerWidget {
  const _LensCategoryChips({required this.categories});

  final List<String> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedLensCategoryProvider);
    final notifier = ref.read(selectedLensCategoryProvider.notifier);
    Widget chip(String label, bool on, VoidCallback onTap, Key key) => Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm),
          child: _pill(key: key, label: Text(label), selected: on, onSelected: (_) => onTap()),
        );
    return ListView(
      key: const Key('lens-category-list'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      children: [
        chip(context.l10n.filtersAll, selected == null, () => notifier.select(null), const Key('lens-category-all')),
        for (final c in categories) chip(c, selected == c, () => notifier.select(c), Key('lens-category-$c')),
      ],
    );
  }
}

class _FilterStrip extends ConsumerWidget {
  const _FilterStrip({required this.lensMode});

  /// Show the Snap Lenses instead of the 2D filters.
  final bool lensMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = lensMode
        ? ref.watch(visibleSnapLensesProvider)
        : ref.watch(cameraFilterListProvider);
    return filters.when(
      loading: () => const Center(
        child: CircularProgressIndicator(key: Key('filters-loading'), color: Colors.white),
      ),
      error: (_, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.filtersLoadFailed, style: const TextStyle(color: Colors.white70)),
            TextButton(
              key: const Key('filters-retry'),
              onPressed: () {
                if (lensMode) {
                  ref.read(cameraKitEngineProvider).refreshLenses();
                  ref.invalidate(snapLensFilterListProvider);
                } else {
                  ref.read(filtersRevisionProvider.notifier).bump();
                }
              },
              child: Text(context.l10n.commonTryAgain),
            ),
          ],
        ),
      ),
      data: (list) {
        if (list.isEmpty) {
          return Center(
            child: Text(
              context.l10n.filtersEmpty,
              key: const Key('filters-empty'),
              style: const TextStyle(color: Colors.white70),
            ),
          );
        }
        return ListView.builder(
          key: const Key('filter-strip'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          // +1: the leading "no filter" tile.
          itemCount: list.length + 1,
          itemBuilder: (context, i) => i == 0
              ? const _NoFilterTile()
              : _FilterTile(filter: list[i - 1]),
        );
      },
    );
  }
}

/// Which layer the custom strip shows (null = all).
class SelectedCustomKind extends Notifier<LookSlot?> {
  @override
  LookSlot? build() => null;

  void select(LookSlot? kind) => state = kind;
}

final selectedCustomKindProvider = NotifierProvider<SelectedCustomKind, LookSlot?>(SelectedCustomKind.new);

/// The custom 3D engine's own panel: All / Hairstyles / Beards chips over a strip of the models. One hairstyle and one beard can be
/// on at once; each is switched on and off on its own. A model that is not on the device yet is downloaded when it is tapped.
class _CustomPanel extends ConsumerWidget {
  const _CustomPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedCustomKindProvider);
    final notifier = ref.read(selectedCustomKindProvider.notifier);
    Widget chip(String label, LookSlot? kind, Key key) => Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm),
          child: _pill(key: key, label: Text(label), selected: selected == kind, onSelected: (_) => notifier.select(kind)),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            key: const Key('custom-kind-list'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            children: [
              chip(context.l10n.filtersAll, null, const Key('custom-kind-all')),
              chip(context.l10n.exploreChipHairstyles, LookSlot.hair, const Key('custom-kind-hair')),
              chip(context.l10n.exploreChipBeards, LookSlot.beard, const Key('custom-kind-beard')),
              chip(context.l10n.chipMoustaches, LookSlot.moustache, const Key('custom-kind-moustache')),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        const SizedBox(height: FilterBrowser.thumbSize + 28, child: _CustomStrip()),
      ],
    );
  }
}

/// The 3D carousel: circular human previews with their names, scrolling smoothly. Choosing a look (here, from Explore, or by a Try On)
/// scrolls it into the middle, so the selected one is always in sight.
class _CustomStrip extends ConsumerStatefulWidget {
  const _CustomStrip();

  @override
  ConsumerState<_CustomStrip> createState() => _CustomStripState();
}

class _CustomStripState extends ConsumerState<_CustomStrip> {
  // One tile: its width plus the gap to the next one.
  static const double _extent = FilterBrowser.thumbSize + 8 + AppSpacing.sm;
  final _scroll = ScrollController();
  List<CustomArFilterSpec> _specs = const [];

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reveal(Set<String> before, Set<String> after) {
    final fresh = after.difference(before);
    if (fresh.isEmpty || !_scroll.hasClients) return;
    final at = _specs.indexWhere((s) => s.filterId == fresh.first);
    if (at < 0) return;
    final position = _scroll.position;
    // +1: the "no filter" tile comes first.
    final target = ((at + 1) * _extent - (position.viewportDimension - _extent) / 2).clamp(0.0, position.maxScrollExtent);
    if ((target - position.pixels).abs() < _extent / 2) return; // already in view
    _scroll.animateTo(target, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final kind = ref.watch(selectedCustomKindProvider);
    // Until the list is read (or if it cannot be) the two bundled prototype models are still there.
    final library = ref.watch(customArLibraryProvider).value ?? CustomArLibrary.prototype;
    _specs = kind == null ? library.all : library.ofSlot(kind).toList();
    ref.listen(cameraControllerProvider.select((s) => s.customActiveIds), (before, after) => _reveal(before ?? const {}, after));
    return ListView.builder(
      key: const Key('custom-filter-strip'),
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      itemExtent: _extent,
      itemCount: _specs.length + 1,
      itemBuilder: (_, i) => i == 0 ? const _NoFilterTile() : _CustomTile(spec: _specs[i - 1]),
    );
  }
}

class _CustomTile extends ConsumerWidget {
  const _CustomTile({required this.spec});

  final CustomArFilterSpec spec;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(cameraControllerProvider.select((s) => s.customActiveIds.contains(spec.filterId)));
    final loading = ref.watch(cameraControllerProvider.select((s) => s.loadingFilterId == spec.filterId));
    return _Tile(
      key: Key('filter-${spec.filterId}'),
      label: spec.name, // short, so it is not cut off under the thumbnail; the kind is already the chip / the thumbnail
      selected: on,
      loading: loading,
      onTap: () => ref.read(cameraControllerProvider.notifier).selectFilter(spec.toArFilter()),
      child: _CustomThumb(spec: spec),
    );
  }
}

class _CustomThumb extends StatelessWidget {
  const _CustomThumb({required this.spec});

  final CustomArFilterSpec spec;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(spec.slot == LookSlot.hair ? Icons.face_retouching_natural : Icons.face_6, color: Colors.white70);
    // The realistic human preview; only a picture: tapping the tile applies the 3D model of the same filter id.
    return FilterPreviewImage(asset: spec.thumbnailAsset, url: spec.thumbnailUrl, cacheWidth: 240, placeholder: icon);
  }
}

class _NoFilterTile extends ConsumerWidget {
  const _NoFilterTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(cameraControllerProvider.select((s) => s.activeFilter));
    return _Tile(
      key: const Key('filter-none'),
      label: context.l10n.filtersNone,
      selected: active == null,
      loading: false,
      onTap: () => ref.read(cameraControllerProvider.notifier).selectFilter(null),
      child: const Icon(Icons.block, color: Colors.white70),
    );
  }
}

class _FilterTile extends ConsumerWidget {
  const _FilterTile({required this.filter});

  final FilterSummary filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeId = ref.watch(cameraControllerProvider.select((s) => s.activeFilter?.id));
    final loadingId = ref.watch(cameraControllerProvider.select((s) => s.loadingFilterId));
    final url = filter.thumbnailUrl;
    final thumbAsset = filter.thumbnailAsset;
    return _Tile(
      key: Key('filter-${filter.id}'),
      label: filter.name,
      selected: activeId == filter.id,
      loading: loadingId == filter.id,
      onTap: () {
        // A bundled filter carries its own placement (the long hairstyles sit lower).
        final bundled = ref.read(bundledFiltersProvider).where((b) => b.id == filter.id);
        ref.read(cameraControllerProvider.notifier).selectFilter(
              bundled.isNotEmpty
                  ? bundled.first.toArFilter()
                  : ArFilter(
                      id: filter.id,
                      name: filter.name,
                      categoryId: filter.categoryId,
                      categoryName: filter.categoryName,
                      thumbnailUrl: url,
                      // Automatic alignment generated by the backend (null for older filters).
                      placement: filter.placement,
                    ),
            );
      },
      child: thumbAsset != null
          ? Image.asset(
              thumbAsset,
              fit: BoxFit.cover,
              // Decode at thumbnail size, not full resolution.
              cacheWidth: (FilterBrowser.thumbSize * 3).round(),
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54),
            )
          : url == null
              ? const Icon(Icons.auto_awesome, color: Colors.white54)
              : Image.network(
                  url,
                  fit: BoxFit.cover,
                  // Decode at thumbnail size, not full resolution: 150 filters.
                  cacheWidth: (FilterBrowser.thumbSize * 3).round(),
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54),
                  loadingBuilder: (_, child, progress) => progress == null
                      ? child
                      : const Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54),
                          ),
                        ),
                ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.selected,
    required this.loading,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final bool loading;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: FilterBrowser.thumbSize + 8,
            child: Column(
              children: [
                // The chosen lens grows and gets a bright ring, like the lens carousel in Snapchat.
                AnimatedScale(
                  scale: selected ? 1.1 : 1.0,
                  duration: const Duration(milliseconds: 160),
                  child: Container(
                    width: FilterBrowser.thumbSize,
                    height: FilterBrowser.thumbSize,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      shape: BoxShape.circle,
                      border: Border.all(color: selected ? Colors.white : Colors.white30, width: selected ? 3.5 : 1.5),
                      boxShadow: selected ? const [BoxShadow(color: Color(0x66000000), blurRadius: 10)] : null,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Center(child: child),
                        if (loading)
                          const ColoredBox(
                            color: Colors.black54,
                            child: Center(
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 4)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
