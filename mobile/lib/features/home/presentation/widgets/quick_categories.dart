import 'package:flutter/material.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../models/filter_models.dart';
import '../../../../shared/widgets/wave_page.dart';
import '../home_actions.dart';

/// The category in [categories] whose name contains [keyword] (any case), or null. Categories are
/// named by the admin, so the quick cards find theirs by name.
FilterCategory? categoryMatching(List<FilterCategory> categories, String keyword) {
  final k = keyword.toLowerCase();
  for (final c in categories) {
    if (c.name.toLowerCase().contains(k)) return c;
  }
  return null;
}

/// Four shortcut cards: Hair Styles, Beard Styles, Face Filters and all Categories. Each opens the
/// matching category in Explore (or everything when no category matches).
class QuickCategories extends StatelessWidget {
  const QuickCategories({required this.categories, super.key});

  final List<FilterCategory> categories;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final cards = [
      (
        key: 'home-cat-hair',
        label: l10n.homeHairStyles,
        icon: Icons.content_cut_rounded,
        fill: const Color(0xFFE3F1FD),
        color: const Color(0xFF0A74E8),
        id: categoryMatching(categories, 'hair')?.id,
      ),
      (
        key: 'home-cat-beard',
        label: l10n.homeBeardStyles,
        icon: Icons.face_retouching_natural,
        fill: const Color(0xFFEAE8FB),
        color: const Color(0xFF5B4FC9),
        id: categoryMatching(categories, 'beard')?.id,
      ),
      (
        key: 'home-cat-face',
        label: l10n.homeFaceFilters,
        icon: Icons.auto_awesome,
        fill: const Color(0xFFDDF5EE),
        color: const Color(0xFF12A183),
        id: categoryMatching(categories, 'face')?.id,
      ),
      (
        key: 'home-cat-all',
        label: l10n.homeCategories,
        icon: Icons.grid_view_rounded,
        fill: const Color(0xFFFDEBDD),
        color: const Color(0xFFF08A3C),
        id: null,
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      // IntrinsicHeight: a label that wraps to two lines makes all four cards the same height.
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: Material(
                color: style.light ? cards[i].fill : style.card,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  key: Key(cards[i].key),
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => openExplore(context, categoryId: cards[i].id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(cards[i].icon, color: cards[i].color, size: 30),
                        const SizedBox(height: 8),
                        Text(
                          cards[i].label,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: style.navy,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
          ],
        ),
      ),
    );
  }
}
