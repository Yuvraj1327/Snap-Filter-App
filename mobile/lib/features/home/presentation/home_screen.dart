import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_constants.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/state_views.dart';
import '../../ads/application/ad_controller.dart';
import '../../ads/presentation/ad_banner.dart';

/// Home: entry points to the camera and the gallery.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider.select((s) => s.profile));
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appName),
        actions: [
          IconButton(
            tooltip: l10n.homeGallery,
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () => context.push(AppRoutes.gallery),
          ),
          IconButton(
            tooltip: l10n.homeProfile,
            icon: const Icon(Icons.person_outline),
            onPressed: () => context.push(AppRoutes.profile),
          ),
          IconButton(
            tooltip: l10n.homeSettings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push(AppRoutes.settings),
          ),
        ],
      ),
      body: EmptyState(
        icon: Icons.auto_awesome_outlined,
        title: l10n.homeGreeting(profile?.displayNameOrNull ?? l10n.homeGreetingFallback),
        message: l10n.homeBody,
        actionLabel: l10n.homeOpenCamera,
        onAction: () async {
          await context.push(AppRoutes.camera);
          // Back from the camera: a good moment for a (rarely shown) full-screen ad,
          // never while the camera is open or a photo is being taken.
          if (context.mounted) await ref.read(adControllerProvider.notifier).maybeShowInterstitial();
        },
      ),
      bottomNavigationBar: const AdBanner(),
    );
  }
}
