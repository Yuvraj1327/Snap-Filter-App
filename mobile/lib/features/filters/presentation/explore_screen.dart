import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/wave_page.dart';
import '../../home/presentation/home_actions.dart';
import '../application/explore_providers.dart';
import '../application/filter_providers.dart';
import '../application/snap_lens_providers.dart';
import '../domain/explore_filter.dart';
import 'explore_filter_card.dart';

/// Explore: one library of every usable look, whichever engine runs it (2D filters, Snap Lenses, published 3D
/// Lenses). Search, chips (All / Hairstyles / Beards / 3D AR / Legacy 2D Filters, plus Snap Lenses where Camera Kit runs) and a source badge on each card; browsing
/// never opens the camera. "Try On" opens it with that filter, in the engine the filter needs.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({this.initialCategoryId, super.key});

  /// A catalogue category id (the Home shortcuts): it selects the chip whose kind that category is.
  final String? initialCategoryId;

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final _search = TextEditingController();
  ExploreTab _tab = ExploreTab.all;
  bool _initialApplied = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _applyInitialCategory() {
    final id = widget.initialCategoryId;
    if (_initialApplied || id == null) return;
    final categories = ref.watch(filterCategoriesProvider).value;
    if (categories == null) return;
    _initialApplied = true;
    for (final c in categories) {
      if (c.id == id) {
        _tab = switch (lookCategoryForText(c.name)) {
          LookCategory.hairstyles => ExploreTab.hairstyles,
          LookCategory.beards => ExploreTab.beards,
          LookCategory.snapLenses => ExploreTab.snap,
          null => ExploreTab.all,
        };
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    _applyInitialCategory();
    final library = ref.watch(exploreFiltersProvider);

    Widget chip(String label, ExploreTab value, Key key) {
      final selected = _tab == value;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          key: key,
          label: Text(label),
          selected: selected,
          onSelected: (_) => setState(() => _tab = value),
          showCheckmark: false,
          selectedColor: style.accent,
          labelStyle: TextStyle(color: selected ? Colors.white : style.navy, fontWeight: FontWeight.w600),
          backgroundColor: style.light ? Colors.white.withValues(alpha: 0.85) : null,
          side: BorderSide(color: selected ? style.accent : style.cardBorder),
        ),
      );
    }

    return WavePage(
      title: l10n.exploreTitle,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: TextField(
              key: const Key('explore-search'),
              controller: _search,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.exploreSearchHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('explore-search-clear'),
                        tooltip: l10n.exploreClearSearch,
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(_search.clear),
                      ),
                filled: true,
                fillColor: style.light ? Colors.white.withValues(alpha: 0.9) : null,
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: style.cardBorder)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: style.cardBorder)),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              key: const Key('explore-categories'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                chip(l10n.filtersAll, ExploreTab.all, const Key('explore-all')),
                chip(l10n.exploreChipHairstyles, ExploreTab.hairstyles, const Key('explore-hairstyles')),
                chip(l10n.exploreChipBeards, ExploreTab.beards, const Key('explore-beards')),
                chip(l10n.exploreChip3dAr, ExploreTab.ar3d, const Key('explore-3d')),
                chip(l10n.exploreChipLegacy2d, ExploreTab.legacy2d, const Key('explore-legacy2d')),
                // Snap Lenses exist only where Camera Kit runs (otherwise the chip would always be empty).
                if (library.value?.any(ExploreTab.snap.matches) ?? false)
                  chip(l10n.exploreChipSnap, ExploreTab.snap, const Key('explore-snap')),
              ],
            ),
          ),
          Expanded(
            child: library.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.filtersLoadFailed, style: TextStyle(color: style.body)),
                    TextButton(
                      key: const Key('explore-retry'),
                      onPressed: () => ref.read(filtersRevisionProvider.notifier).bump(),
                      child: Text(l10n.commonTryAgain),
                    ),
                  ],
                ),
              ),
              data: (all) {
                final shown = filterExplore(all, query: _search.text, tab: _tab);
                if (shown.isEmpty) {
                  final searching = all.isNotEmpty;
                  return Center(
                    child: Text(
                      searching ? l10n.exploreNoResults : l10n.filtersEmpty,
                      key: Key(searching ? 'explore-no-results' : 'explore-empty'),
                      style: TextStyle(color: style.body),
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.read(filtersRevisionProvider.notifier).bump();
                    await ref.read(exploreFiltersProvider.future).catchError((_) => <ExploreFilter>[]);
                  },
                  child: GridView.builder(
                    key: const Key('explore-grid'),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 200,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.66,
                    ),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final item = shown[i];
                      return ExploreFilterCard(
                        filter: item,
                        onTryOn: () => openCamera(context, ref, tryOn: TryOnRequest(filter: item.arFilter, source: item.source)),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
