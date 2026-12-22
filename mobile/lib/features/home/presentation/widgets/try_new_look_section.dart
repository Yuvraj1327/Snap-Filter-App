import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../shared/widgets/wave_page.dart';
import '../../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../../custom_ar/prototype/domain/custom_ar_catalog.dart';
import '../../../custom_ar/renderer/domain/ar_fit_profile.dart';
import '../../../filters/application/explore_providers.dart';
import '../../../filters/application/filter_providers.dart' show bundledFiltersProvider;
import '../../../filters/data/bundled_filters.dart' show BundledFilter;
import '../../../filters/domain/explore_filter.dart';
import '../../../filters/presentation/explore_filter_card.dart' show SourceBadge;
import '../../../filters/presentation/filter_preview_image.dart';
import '../home_actions.dart';
import 'section_header.dart';

/// "Explore Filters": the 3D hairstyles and beards as portrait cards with their realistic human previews. A card applies exactly the
/// 3D model of the same filter id (the preview is only the picture); See All opens Explore. It uses the filter library directly (the
/// bundled models are there at once, and filters published later join it), so it never waits for the network, and it only exists when
/// the 3D engine can run on this phone, so Home never shows a card that would not work.
class TryNewLookSection extends ConsumerWidget {
  const TryNewLookSection({super.key});

  static const int maxLooks = 12;

  /// Hairstyles and beards alternately, so the row shows both kinds instead of all the hairstyles first.
  static List<CustomArFilterSpec> mix(List<CustomArFilterSpec> all) {
    final hair = [for (final s in all) if (s.kind == ArFitKind.hair) s];
    final beards = [for (final s in all) if (s.kind == ArFitKind.beard) s];
    return [
      for (var i = 0; i < hair.length || i < beards.length; i++) ...[
        if (i < hair.length) hair[i],
        if (i < beards.length) beards[i],
      ],
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checked = ref.watch(customArAvailableProvider);
    if (!checked.hasValue) return const SizedBox.shrink(); // no flash of cards that may turn out to be the wrong kind
    final library = ref.watch(customArLibraryProvider).value ?? CustomArLibrary.prototype;
    // On a phone that can run the 3D engine: the 3D filters. Otherwise the existing 2D filters of the same names, with the same portraits,
    // so the section is never empty (a tap applies the existing 2D filter with its existing id; nothing new is created).
    final looks = <_Look>[
      if (checked.value == true)
        for (final s in mix(library.all))
          _Look(
            key: s.filterId,
            name: s.name,
            category: s.categoryName,
            asset: s.thumbnailAsset,
            url: s.thumbnailUrl,
            request: TryOnRequest(filter: s.toArFilter(), source: FilterSource.custom3d),
            source: FilterSource.custom3d,
          )
      else
        for (final f in _mix2d(ref.watch(bundledFiltersProvider)))
          _Look(
            key: f.id,
            name: f.name,
            category: f.categoryName,
            asset: 'assets/models/previews/${f.slug}.webp',
            request: TryOnRequest(filter: f.toArFilter(), source: FilterSource.overlay2d),
            source: FilterSource.overlay2d,
          ),
    ].take(maxLooks).toList();
    if (looks.isEmpty) return const SizedBox.shrink();
    final style = WaveStyle.of(context);
    return Column(
      key: const Key('home-new-look'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeSectionHeader(
          title: context.l10n.homeExploreFilters,
          emoji: '💈',
          seeAllKey: const Key('home-new-look-see-all'),
          onSeeAll: () => openExplore(context),
        ),
        SizedBox(
          height: 188,
          child: ListView.separated(
            key: const Key('home-new-look-list'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: looks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final look = looks[i];
              // (the key of a card is the id of the filter it applies)
              return Semantics(
                button: true,
                label: '${look.name}, ${look.source.label}',
                child: GestureDetector(
                  key: Key('home-new-look-${look.key}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => openCamera(context, ref, tryOn: look.request),
                  child: SizedBox(
                    width: 118,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 118,
                          height: 140,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            color: const Color(0xFFE6EEF8),
                            border: Border.all(color: style.cardBorder),
                            boxShadow: const [BoxShadow(color: Color(0x1A0B2A5B), blurRadius: 10, offset: Offset(0, 4))],
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              FilterPreviewImage(
                                asset: look.asset,
                                url: look.url,
                                cacheWidth: 360,
                                placeholder: const Center(child: Icon(Icons.face_retouching_natural, color: Colors.black26, size: 34)),
                              ),
                              Positioned(left: 6, top: 6, child: SourceBadge(source: look.source)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          look.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: style.navy, fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          look.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: style.body, fontSize: 11.5),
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

/// One card: the picture, and exactly the request (filter + engine) a tap hands to the camera.
class _Look {
  const _Look({required this.key, required this.name, required this.category, required this.request, required this.source, this.asset, this.url});

  /// The id of the filter this card applies (`custom3d:<slug>` or `bundled-<slug>`).
  final String key;
  final String name;
  final String category;
  final String? asset;
  final String? url;
  final TryOnRequest request;
  final FilterSource source;
}

List<BundledFilter> _mix2d(List<BundledFilter> all) {
  final hair = [for (final f in all) if (!f.isBeard) f];
  final beards = [for (final f in all) if (f.isBeard) f];
  return [
    for (var i = 0; i < hair.length || i < beards.length; i++) ...[
      if (i < hair.length) hair[i],
      if (i < beards.length) beards[i],
    ],
  ];
}
