import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../routing/app_routes.dart';
import '../../../../shared/widgets/wave_page.dart';
import '../home_actions.dart';

/// The tab shown as selected for [location] (a route path), or null when the page is none of them
/// (Profile, Notifications...).
String? navTabFor(String location) {
  final path = Uri.parse(location).path;
  if (path == AppRoutes.home) return 'home';
  if (path == AppRoutes.explore) return 'explore';
  if (path == AppRoutes.gallery) return 'gallery';
  if (path == AppRoutes.settings || path.startsWith('${AppRoutes.settings}/')) return 'settings';
  return null;
}

/// The bottom bar: Home, Explore, a raised Camera button in the middle, Gallery and Settings. It stays
/// on screen while the user moves between pages (see `AppShell`); the tab of the current page is
/// highlighted. The camera is full screen and opens above the bar.
class HomeNavBar extends ConsumerWidget {
  const HomeNavBar({required this.location, super.key});

  /// Path of the page shown above the bar.
  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final tab = navTabFor(location);

    Widget item({
      required Key key,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      String? tooltip,
      bool selected = false,
    }) {
      final color = selected ? style.accent : style.body;
      return Expanded(
        child: Tooltip(
          message: tooltip ?? label,
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: color, size: 26),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 12, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
                  ),
                  const SizedBox(height: 3),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: selected ? 26 : 0,
                    height: 3,
                    decoration: BoxDecoration(color: style.accent, borderRadius: BorderRadius.circular(3)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final cameraButton = Tooltip(
      message: l10n.homeOpenCamera,
      child: Material(
        color: style.accent,
        shape: const CircleBorder(),
        elevation: 5,
        shadowColor: const Color(0x590A74E8),
        child: InkWell(
          key: const Key('home-camera'),
          customBorder: const CircleBorder(),
          onTap: () => openCamera(context, ref),
          child: const Padding(
            padding: EdgeInsets.all(18),
            child: Icon(Icons.photo_camera_outlined, color: Colors.white, size: 32),
          ),
        ),
      ),
    );

    // The camera button rises above the bar. It sits in the same Stack (not nudged out of the bar's
    // box) so its whole circle, including the part above the bar, can be tapped.
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 30),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: style.light ? Colors.white : style.card,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: const [BoxShadow(color: Color(0x1F0A74E8), blurRadius: 24, offset: Offset(0, -6))],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    item(
                      key: const Key('nav-home'),
                      icon: Icons.home_rounded,
                      label: l10n.homeNavHome,
                      selected: tab == 'home',
                      onTap: () => context.go(AppRoutes.home),
                    ),
                    item(
                      key: const Key('nav-explore'),
                      icon: Icons.grid_view_rounded,
                      label: l10n.homeNavExplore,
                      selected: tab == 'explore',
                      onTap: () => context.go(AppRoutes.explore),
                    ),
                    const Expanded(child: SizedBox.shrink()),
                    item(
                      key: const Key('nav-gallery'),
                      icon: Icons.photo_library_outlined,
                      label: l10n.homeGallery,
                      selected: tab == 'gallery',
                      onTap: () => context.go(AppRoutes.gallery),
                    ),
                    item(
                      key: const Key('nav-settings'),
                      icon: Icons.settings_outlined,
                      label: l10n.homeSettings,
                      selected: tab == 'settings',
                      onTap: () => context.go(AppRoutes.settings),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        cameraButton,
      ],
    );
  }
}
