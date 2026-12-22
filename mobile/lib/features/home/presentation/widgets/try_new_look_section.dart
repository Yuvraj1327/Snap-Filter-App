import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../shared/widgets/wave_page.dart';
import '../../../filters/application/explore_providers.dart';
import '../../../filters/domain/explore_filter.dart';
import '../../../filters/presentation/filter_preview_image.dart';
import '../home_actions.dart';
import 'section_header.dart';

/// "Try Your New Look": a short row of the 3D hairstyles and beards (realistic previews). Tapping one opens the camera with exactly
/// that 3D model applied; See All opens Explore. It only exists when the 3D engine can run here and there is something to show, so
/// Home never gets an empty or broken block.
class TryNewLookSection extends ConsumerWidget {
  const TryNewLookSection({super.key});

  static const int maxLooks = 10;

  /// Hairstyles and beards alternately, so the row shows both kinds instead of ten hairstyles first.
  static List<ExploreFilter> _mix(List<ExploreFilter> all) {
    final hair = [for (final f in all) if (f.category == LookCategory.hairstyles) f];
    final beards = [for (final f in all) if (f.category != LookCategory.hairstyles) f];
    return [
      for (var i = 0; i < hair.length || i < beards.length; i++) ...[
        if (i < hair.length) hair[i],
        if (i < beards.length) beards[i],
      ],
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(exploreFiltersProvider).value ?? const <ExploreFilter>[];
    final looks = _mix([for (final f in library) if (f.source == FilterSource.custom3d) f]).take(maxLooks).toList();
    if (looks.isEmpty) return const SizedBox.shrink();
    final style = WaveStyle.of(context);
    return Column(
      key: const Key('home-new-look'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: context.l10n.homeTryNewLook,
          emoji: '💈',
          seeAllKey: const Key('home-new-look-see-all'),
          onSeeAll: () => openExplore(context),
        ),
        SizedBox(
          height: 112,
          child: ListView.separated(
            key: const Key('home-new-look-list'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: looks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final look = looks[i];
              return Semantics(
                button: true,
                label: look.name,
                child: InkWell(
                  key: Key('home-new-look-${look.arFilter.id}'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => openCamera(context, ref, tryOn: TryOnRequest(filter: look.arFilter, source: look.source)),
                  child: SizedBox(
                    width: 78,
                    child: Column(
                      children: [
                        Container(
                          width: 76,
                          height: 76,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFFE6EEF8),
                            border: Border.all(color: style.accent, width: 2.5),
                          ),
                          child: FilterPreviewImage(
                            asset: look.thumbnailAsset,
                            url: look.thumbnailUrl,
                            cacheWidth: 240,
                            placeholder: const Center(child: Icon(Icons.face_retouching_natural, color: Colors.black26)),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          look.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: style.navy, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
