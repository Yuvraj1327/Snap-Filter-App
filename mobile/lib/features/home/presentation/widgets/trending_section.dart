import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../models/filter_models.dart';
import '../../../../shared/widgets/wave_page.dart';
import '../../../filters/application/filter_providers.dart';
import '../../../filters/presentation/filter_card.dart';
import '../home_actions.dart';
import 'section_header.dart';

/// "Trending Looks": the filters the admin featured, as a swipeable row of pictures with favourite
/// hearts. When none are featured yet it shows the first filters of the catalogue instead.
class TrendingSection extends ConsumerWidget {
  const TrendingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final featured = ref.watch(featuredFiltersProvider);
    final all = ref.watch(allFiltersProvider);

    // Featured first; the catalogue is only a fallback while nothing is featured.
    final looks = featured.value?.isNotEmpty == true
        ? featured.value!
        : (all.value ?? const <FilterSummary>[]);
    final loading = featured.isLoading || (featured.value?.isEmpty == true && all.isLoading);
    final failed = featured.hasError && all.hasError;

    Widget body;
    if (looks.isNotEmpty) {
      body = LayoutBuilder(
        builder: (context, c) {
          // About 3.6 cards across, so the next one peeks out and invites a swipe.
          final width = ((c.maxWidth - 40) / 3.6).clamp(96.0, 190.0);
          return SizedBox(
            height: width * 1.2,
            child: ListView.separated(
              key: const Key('trending-list'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: looks.length.clamp(0, 20),
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) => SizedBox(
                width: width,
                child: FilterCard(filter: looks[i], onTap: () => openCamera(context, ref)),
              ),
            ),
          );
        },
      );
    } else if (loading) {
      body = const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
    } else {
      body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                failed ? l10n.homeSectionLoadFailed : l10n.homeNoLooks,
                key: const Key('trending-empty'),
                style: TextStyle(color: style.body),
              ),
            ),
            if (failed)
              TextButton(
                onPressed: () => ref.read(filtersRevisionProvider.notifier).bump(),
                child: Text(l10n.commonTryAgain),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: l10n.homeTrending,
          emoji: '🔥',
          seeAllKey: const Key('trending-see-all'),
          onSeeAll: () => openExplore(context),
        ),
        body,
      ],
    );
  }
}
