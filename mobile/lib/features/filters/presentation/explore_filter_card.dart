import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/wave_page.dart';
import '../application/favorites_controller.dart';
import '../domain/explore_filter.dart';

/// One look in the Explore grid: thumbnail with its source badge, name, category and a Try On button.
/// Browsing never opens the camera; only [onTryOn] (the button or the card) does.
class ExploreFilterCard extends ConsumerWidget {
  const ExploreFilterCard({required this.filter, required this.onTryOn, super.key});

  final ExploreFilter filter;
  final VoidCallback onTryOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final favouriteId = filter.summaryId;
    final favourite = favouriteId != null && ref.watch(favoritesProvider.select((ids) => ids.contains(favouriteId)));
    return Semantics(
      label: '${filter.name}, ${filter.source.label}, ${filter.source.typeLabel}',
      child: Material(
        color: style.light ? Colors.white.withValues(alpha: 0.9) : Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: style.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: InkWell(
                  key: Key('explore-card-${filter.key}'),
                  onTap: onTryOn,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _Thumbnail(filter: filter),
                      Positioned(left: 8, top: 8, child: SourceBadge(source: filter.source)),
                      if (favouriteId != null)
                        Positioned(
                          top: 0,
                          right: 0,
                          child: IconButton(
                            key: Key('favourite-$favouriteId'),
                            tooltip: favourite ? l10n.homeRemoveFavourite : l10n.homeAddFavourite,
                            visualDensity: VisualDensity.compact,
                            onPressed: () => ref.read(favoritesProvider.notifier).toggle(favouriteId),
                            icon: Icon(
                              favourite ? Icons.favorite : Icons.favorite_border,
                              color: favourite ? const Color(0xFFFF4D6D) : Colors.white,
                              shadows: const [Shadow(color: Color(0x66000000), blurRadius: 6)],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      filter.name,
                      key: Key('explore-name-${filter.key}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: style.navy, fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${filter.categoryName} · ${filter.source.typeLabel}',
                      key: Key('explore-meta-${filter.key}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: style.body, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                child: SizedBox(
                  height: 32,
                  child: FilledButton(
                    key: Key('explore-tryon-${filter.key}'),
                    onPressed: onTryOn,
                    style: FilledButton.styleFrom(
                      backgroundColor: style.accent,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                      textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    child: Text(l10n.exploreTryOn),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.filter});

  final ExploreFilter filter;

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: Color(0xFFE6EEF8),
      child: Center(child: Icon(Icons.auto_awesome, color: Colors.black26, size: 34)),
    );
    const broken = ColoredBox(
      color: Color(0xFFE6EEF8),
      child: Center(child: Icon(Icons.broken_image_outlined, color: Colors.black26)),
    );
    final asset = filter.thumbnailAsset;
    final url = filter.thumbnailUrl;
    if (asset != null) {
      return Image.asset(asset, fit: BoxFit.cover, cacheWidth: 400, excludeFromSemantics: true, errorBuilder: (_, _, _) => broken);
    }
    if (url == null) return placeholder;
    return Image.network(url, fit: BoxFit.cover, cacheWidth: 400, excludeFromSemantics: true, errorBuilder: (_, _, _) => broken);
  }
}

/// "2D Filter" / "Snap AR" / "3D AR": where the look comes from. Each source has its own colour.
class SourceBadge extends StatelessWidget {
  const SourceBadge({required this.source, super.key});

  final FilterSource source;

  @override
  Widget build(BuildContext context) {
    final color = switch (source) {
      FilterSource.overlay2d => const Color(0xFF2F6FED),
      FilterSource.snapAr => const Color(0xFFB08900),
      FilterSource.ar3d => const Color(0xFF7A3FD1),
      FilterSource.custom3d => const Color(0xFF0F9D78),
    };
    return DecoratedBox(
      key: Key('source-badge-${source.name}'),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          source.label,
          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.2),
        ),
      ),
    );
  }
}
