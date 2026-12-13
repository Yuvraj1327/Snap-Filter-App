import 'package:flutter/material.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../shared/widgets/wave_page.dart';

/// "Trending Looks 🔥" on the left, "See All →" on the right.
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({required this.title, required this.onSeeAll, this.emoji, this.seeAllKey, super.key});

  final String title;
  final String? emoji;
  final VoidCallback onSeeAll;
  final Key? seeAllKey;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 12, 8),
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: style.navy, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3),
            ),
          ),
          if (emoji != null) ...[
            const SizedBox(width: 6),
            ExcludeSemantics(child: Text(emoji!, style: const TextStyle(fontSize: 18))),
          ],
          const Spacer(),
          TextButton(
            key: seeAllKey,
            onPressed: onSeeAll,
            style: TextButton.styleFrom(foregroundColor: style.accent, textStyle: const TextStyle(fontWeight: FontWeight.w700)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text(context.l10n.homeSeeAll), const SizedBox(width: 4), const Icon(Icons.arrow_forward_rounded, size: 18)],
            ),
          ),
        ],
      ),
    );
  }
}
