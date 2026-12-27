import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config/app_config.dart';
import 'config/env_file.dart';
import 'core/connectivity/connectivity_controller.dart';
import 'core/connectivity/connectivity_service.dart';
import 'core/providers/providers.dart';
import 'features/auth/data/supabase_auth_repository.dart';
import 'features/ads/application/ad_controller.dart';
import 'features/filters/application/favorites_controller.dart';
import 'features/filters/data/favorites_store.dart';
import 'features/filters/application/snap_lens_providers.dart';
import 'features/filters/data/snap_lens_cache.dart';
import 'features/localization/application/locale_controller.dart';
import 'features/localization/data/locale_store.dart';
import 'features/notifications/application/push_controller.dart';
import 'features/notifications/data/device_store.dart';
import 'features/notifications/data/push_service.dart';
import 'features/onboarding/application/onboarding_controller.dart';
import 'features/onboarding/data/onboarding_store.dart';
import 'features/settings/application/theme_controller.dart';
import 'features/settings/data/theme_store.dart';
import 'features/subscription/application/subscription_providers.dart';
import 'features/subscription/data/purchase_service.dart';
import 'utils/app_logger.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --dart-define values win. In a local debug run the linked .env (assets/env/app.env) fills the rest,
  // so a plain `flutter run` works without any flag. Release builds never read it.
  final config = AppConfig.fromEnvironment(fallback: await loadDevEnvFile());
  if (!config.isConfigured) {
    AppLogger.error(
      'Missing config: ${config.missingRequiredKeys.join(', ')}. Create mobile/.env from .env.example and link it '
      'with: ln -s ../../.env assets/env/app.env (or run with --dart-define-from-file=.env).',
    );
    // Show a clear on-screen message instead of crashing in Supabase.initialize.
    runApp(_MissingConfigApp(missing: config.missingRequiredKeys));
    return;
  }

  // Only the public client key is used here (legacy anon key or the newer
  // sb_publishable_ key; both go in SUPABASE_ANON_KEY). The SDK persists the session and
  // refreshes tokens automatically.
  // The three start-up tasks do not depend on each other, so they run concurrently instead of
  // one after another (shorter time to the first frame). Firebase only starts when its settings
  // were supplied; otherwise push reports itself as off.
  final (_, prefs, push) = await (
    Supabase.initialize(url: config.supabaseUrl, publishableKey: config.supabaseAnonKey),
    SharedPreferences.getInstance(),
    FirebasePushService.create(config),
  ).wait;

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        // Reachability is verified against the backend's health endpoint, never inferred from Wi-Fi / mobile-data state.
        connectivityServiceProvider.overrideWithValue(HttpConnectivityService(apiBaseUrl: config.apiBaseUrl)),
        localeStoreProvider.overrideWithValue(SharedPreferencesLocaleStore(prefs)),
        themeStoreProvider.overrideWithValue(SharedPreferencesThemeStore(prefs)),
        deviceStoreProvider.overrideWithValue(SharedPreferencesDeviceStore(prefs)),
        onboardingStoreProvider.overrideWithValue(SharedPreferencesOnboardingStore(prefs)),
        favoritesStoreProvider.overrideWithValue(SharedPreferencesFavoritesStore(prefs)),
        snapLensCacheProvider.overrideWithValue(SharedPreferencesSnapLensCache(prefs)),
        pushServiceProvider.overrideWithValue(push),
        purchaseServiceProvider.overrideWithValue(InAppPurchaseService()),
        adServiceProvider.overrideWithValue(
          createAdService(config, isIos: defaultTargetPlatform == TargetPlatform.iOS),
        ),
        beforeSignOutProvider.overrideWith(
          (ref) => () => ref.read(pushControllerProvider.notifier).unregisterDevice(),
        ),
        afterAccountDeletedProvider.overrideWith(
          (ref) => () => ref.read(pushControllerProvider.notifier).forgetDevice(),
        ),
        authRepositoryProvider.overrideWithValue(
          SupabaseAuthRepository(
            Supabase.instance.client.auth,
            emailRedirectUrl: config.authRedirectUrl,
          ),
        ),
      ],
      child: const SnapFilterApp(),
    ),
  );
}

class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp({required this.missing});

  final List<String> missing;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'App configuration is missing: ${missing.join(', ')}.\n\n'
              'Run with --dart-define-from-file=.env (see .env.example).',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
