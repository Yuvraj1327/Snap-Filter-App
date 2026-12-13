import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../models/filter_models.dart';
import '../../../shared/widgets/wave_page.dart';
import '../../home/presentation/home_actions.dart';
import '../application/filter_providers.dart';
import 'filter_card.dart';

/// Explore / "See all": every available look in a grid, filtered by category chips. Tapping a look
/// opens the camera, where it can be tried on.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({this.initialCategoryId, super.key});

  final String? initialCategoryId;

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  late String? _category = widget.initialCategoryId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final categories = ref.watch(filterCategoriesProvider).value ?? const <FilterCategory>[];
    final filters = ref.watch(filtersByCategoryProvider(_category));

    Widget chip(String label, bool selected, VoidCallback onTap, Key key) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            key: key,
            label: Text(label),
            selected: selected,
            onSelected: (_) => onTap(),
            showCheckmark: false,
            selectedColor: style.accent,
            labelStyle: TextStyle(color: selected ? Colors.white : style.navy, fontWeight: FontWeight.w600),
            backgroundColor: style.light ? Colors.white.withValues(alpha: 0.85) : null,
            side: BorderSide(color: selected ? style.accent : style.cardBorder),
          ),
        );

    return WavePage(
      title: l10n.exploreTitle,
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              key: const Key('explore-categories'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                chip(l10n.filtersAll, _category == null, () => setState(() => _category = null),
                    const Key('explore-all')),
                for (final c in categories)
                  chip(c.name, _category == c.id, () => setState(() => _category = c.id),
                      Key('explore-${c.id}')),
              ],
            ),
          ),
          Expanded(
            child: filters.when(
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
              data: (list) => list.isEmpty
                  ? Center(
                      child: Text(l10n.filtersEmpty, key: const Key('explore-empty'), style: TextStyle(color: style.body)),
                    )
                  : RefreshIndicator(
                      onRefresh: () async {
                        ref.read(filtersRevisionProvider.notifier).bump();
                        await ref.read(filtersByCategoryProvider(_category).future).catchError((_) => <FilterSummary>[]);
                      },
                      child: GridView.builder(
                        key: const Key('explore-grid'),
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 200,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.85,
                        ),
                        itemCount: list.length,
                        itemBuilder: (context, i) =>
                            FilterCard(filter: list[i], onTap: () => openCamera(context, ref)),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
