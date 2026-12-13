import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../models/filter_models.dart';
import '../../../../shared/widgets/wave_page.dart';
import '../../../filters/application/filter_providers.dart';
import '../home_actions.dart';
import 'section_header.dart';

/// "Popular Collections": the catalogue's categories (first two by the admin's order) with their real
/// looks count and the picture of one of their filters. Hidden until categories load.
class CollectionsSection extends ConsumerWidget {
  const CollectionsSection({super.key});

  static const _fills = [
    [Color(0xFFD3E8FC), Color(0xFFA9D2F9)],
    [Color(0xFFE6E0FA), Color(0xFFCFC4F5)],
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final categories = ref.watch(filterCategoriesProvider).value ?? const <FilterCategory>[];
    final filters = ref.watch(allFiltersProvider).value ?? const <FilterSummary>[];
    final shown = categories.where((c) => c.filterCount > 0).take(2).toList();
    if (shown.isEmpty) return const SizedBox.shrink();

    String? artFor(FilterCategory c) {
      for (final f in filters) {
        if (f.categoryId == c.id && f.thumbnailUrl != null) return f.thumbnailUrl;
      }
      return null;
    }

    final style = WaveStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: l10n.homePopular,
          seeAllKey: const Key('collections-see-all'),
          onSeeAll: () => openExplore(context),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: _CollectionCard(
                    category: shown[i],
                    art: artFor(shown[i]),
                    colors: style.light ? _fills[i % 2] : [style.card, style.card],
                    count: l10n.homeLooksCount(shown[i].filterCount),
                  ),
                ),
              ],
              if (shown.length == 1) const Spacer(),
            ],
          ),
        ),
      ],
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.category, required this.art, required this.colors, required this.count});

  final FilterCategory category;
  final String? art;
  final List<Color> colors;
  final String count;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    // Tall enough for the text at any text size, and never shorter than the design's proportions.
    final minHeight = 118 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Material(
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: InkWell(
            key: Key('collection-${category.id}'),
            onTap: () => openExplore(context, categoryId: category.id),
            child: Stack(
              children: [
                if (art != null)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: 110,
                    child: ShaderMask(
                      shaderCallback: (r) => const LinearGradient(
                        colors: [Colors.transparent, Colors.black, Colors.black],
                        stops: [0, 0.45, 1],
                      ).createShader(r),
                      blendMode: BlendMode.dstIn,
                      child: Image.network(
                        art!,
                        fit: BoxFit.cover,
                        cacheWidth: 300,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        category.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: style.navy, fontSize: 17, fontWeight: FontWeight.w800, height: 1.15),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          child: Text(
                            count,
                            style: const TextStyle(color: Color(0xFF0B1B4D), fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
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
