import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../models/filter_models.dart';
import '../application/favorites_controller.dart';

/// A filter's picture with a favourite heart in the corner and (optionally) its name along the
/// bottom. Tapping the card calls [onTap]; the heart only toggles the favourite.
class FilterCard extends ConsumerWidget {
  const FilterCard({required this.filter, required this.onTap, this.showName = true, super.key});

  final FilterSummary filter;
  final VoidCallback onTap;
  final bool showName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final favourite = ref.watch(favoritesProvider.select((ids) => ids.contains(filter.id)));
    final url = filter.thumbnailUrl;
    return Semantics(
      button: true,
      label: filter.name,
      child: Material(
        color: const Color(0xFFE6EEF8),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('filter-card-${filter.id}'),
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (url == null)
                const Center(child: Icon(Icons.auto_awesome, color: Colors.black26, size: 36))
              else
                Image.network(
                  url,
                  fit: BoxFit.cover,
                  cacheWidth: 400,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) =>
                      const Center(child: Icon(Icons.broken_image_outlined, color: Colors.black26)),
                ),
              if (showName)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0x99000000)],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
                      child: Text(
                        filter.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 2,
                right: 2,
                child: IconButton(
                  key: Key('favourite-${filter.id}'),
                  tooltip: favourite ? l10n.homeRemoveFavourite : l10n.homeAddFavourite,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => ref.read(favoritesProvider.notifier).toggle(filter.id),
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
    );
  }
}
