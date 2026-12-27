import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/connectivity/connectivity_controller.dart';
import 'core/connectivity/connectivity_models.dart';
import 'core/l10n/l10n.dart';
import 'core/providers/providers.dart';
import 'features/ads/application/ad_controller.dart';
import 'features/auth/application/auth_state.dart';
import 'features/custom_ar/prototype/application/custom_ar_providers.dart';
import 'features/localization/application/locale_controller.dart';
import 'features/notifications/application/push_controller.dart';
import 'features/settings/application/theme_controller.dart';
import 'features/subscription/application/purchase_controller.dart';
import 'features/subscription/application/subscription_providers.dart';
import 'routing/app_router.dart';
import 'routing/app_routes.dart';
import 'features/notifications/data/push_service.dart';

/// Starts the things that must run for the whole signed-in session, whichever
/// screen is open:
///
/// - the language saved on the account (when this device has no choice of its own),
/// - push registration and notification taps,
/// - listening for store purchases (the stores re-deliver unfinished ones at launch),
/// - Google Ads,
/// - refreshing the subscription status when the app comes back to the foreground.
class AppSessionServices extends ConsumerStatefulWidget {
  const AppSessionServices({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppSessionServices> createState() => _AppSessionServicesState();
}

class _AppSessionServicesState extends ConsumerState<AppSessionServices>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(authControllerProvider).isAuthenticated) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onSignedIn());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ref.read(authControllerProvider).isAuthenticated) {
      // A subscription can expire or be renewed while the app is closed.
      ref.invalidate(subscriptionStatusProvider);
      ref.invalidate(subscriptionHistoryProvider);
    }
  }

  void _onSignedIn() {
    if (!mounted) return;
    final profile = ref.read(authControllerProvider).profile;
    if (profile != null) {
      ref.read(localeControllerProvider.notifier).reconcileWithAccount(profile.languageCode);
    }
    ref.read(themeControllerProvider.notifier).reconcileWithAccount();
    ref.read(pushControllerProvider.notifier).start();
    // Reading it starts the purchase-stream listener.
    ref.read(purchaseControllerProvider);
    ref.read(adControllerProvider.notifier).start();
    _prefetchModels();
  }

  /// Saves the downloadable 3D models in the background (only online, signed in and on Wi-Fi; see `CustomArPrefetcher`).
  void _prefetchModels() {
    if (!mounted) return;
    final net = ref.read(connectivityControllerProvider);
    if (net.isOnline && net.isUnmetered && ref.read(authControllerProvider).isAuthenticated) {
      unawaited(ref.read(customArPrefetchStarterProvider)());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthStatus>(authControllerProvider.select((s) => s.status), (prev, next) {
      if (next == AuthStatus.authenticated && prev != AuthStatus.authenticated) _onSignedIn();
    });

    // Back online (or onto Wi-Fi): continue saving models for faster looks.
    ref.listen<ConnectivityState>(connectivityControllerProvider, (prev, next) {
      if (next.isOnline && (prev == null || !prev.isOnline || prev.network != next.network)) _prefetchModels();
    });

    // A message arrived while the app is open: say so, with a way to read it.
    ref.listen<PushMessageEvent?>(
      pushControllerProvider.select((s) => s.incoming),
      (_, incoming) {
        if (incoming == null) return;
        final l10n = context.l10n;
        final text = [incoming.title, incoming.body].whereType<String>().join(': ');
        if (text.isNotEmpty) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
              action: SnackBarAction(
                label: l10n.notifView,
                onPressed: () => ref.read(routerProvider).push(_inboxLocation(incoming.notificationId)),
              ),
            ));
        }
        ref.read(pushControllerProvider.notifier).clearIncoming();
      },
    );

    // The user tapped a notification: open the inbox.
    ref.listen<PushMessageEvent?>(
      pushControllerProvider.select((s) => s.opened),
      (_, opened) {
        if (opened == null) return;
        ref.read(routerProvider).push(_inboxLocation(opened.notificationId));
        ref.read(pushControllerProvider.notifier).clearOpened();
      },
    );

    return widget.child;
  }

  String _inboxLocation(String? id) => id == null
      ? AppRoutes.notifications
      : Uri(path: AppRoutes.notifications, queryParameters: {'id': id}).toString();
}
