import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../models/filter_models.dart';
import '../../../theme/app_spacing.dart';
import '../../camera/application/camera_controller.dart';
import '../../camera/application/camera_state.dart';
import '../../camera/domain/ar_models.dart';
import '../application/filter_providers.dart';
import '../application/snap_lens_providers.dart';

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
    final kitAvailable = ref.watch(cameraControllerProvider.select((s) => s.kitAvailable));
    final categories = ref.watch(cameraCategoriesProvider);
    final lensCategories = lensMode ? ref.watch(snapLensCategoriesProvider) : const <String>[];
    final rendersFilters =
        ref.read(cameraControllerProvider.notifier).activeEngine.capabilities.rendersFilters;

    return Material(
      color: Colors.black.withValues(alpha: 0.78),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!rendersFilters) const _EngineNotice(),
              // Snapchat-style source switch: the camera shows one engine at a time (never both).
              if (kitAvailable) _SourceSwitch(lensMode: lensMode),
              if (!lensMode) ...[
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
              if (lensMode && lensCategories.length > 1) ...[
                SizedBox(height: 44, child: _LensCategoryChips(categories: lensCategories)),
                const SizedBox(height: AppSpacing.sm),
              ],
              SizedBox(height: thumbSize + 28, child: _FilterStrip(lensMode: lensMode)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "2D Filters | Snap AR": switches which engine runs the camera. Only offered where Camera Kit is available.
class _SourceSwitch extends ConsumerWidget {
  const _SourceSwitch({required this.lensMode});

  final bool lensMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(cameraControllerProvider.notifier);
    final busy = ref.watch(cameraControllerProvider.select((s) => s.switching || s.capturing));
    Widget chip(String label, bool selected, CameraBackend target, Key key) => Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm),
          child: ChoiceChip(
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
          chip(context.l10n.cameraSource2d, !lensMode, CameraBackend.overlay, const Key('camera-source-2d')),
          chip(context.l10n.cameraSourceSnap, lensMode, CameraBackend.cameraKit, const Key('camera-source-snap')),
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
        child: ChoiceChip(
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
          child: ChoiceChip(key: key, label: Text(label), selected: on, onSelected: (_) => onTap()),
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
                Container(
                  width: FilterBrowser.thumbSize,
                  height: FilterBrowser.thumbSize,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? Colors.white : Colors.transparent,
                      width: 3,
                    ),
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
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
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
