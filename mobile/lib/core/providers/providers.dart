import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/auth/application/auth_state.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/profile/data/profile_repository.dart';
import '../network/api_client.dart';

/// Build-time configuration. Overridden in `main()` (and in tests).
final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError('appConfigProvider must be overridden'),
);

/// Supabase Auth access. Overridden in `main()` once Supabase is initialised.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => throw UnimplementedError('authRepositoryProvider must be overridden'),
);

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    config: ref.watch(appConfigProvider),
    tokens: ref.watch(authRepositoryProvider),
    onSessionExpired: () =>
        ref.read(authControllerProvider.notifier).handleSessionExpired(),
  );
});

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(apiClientProvider)),
);

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

/// `android` or `ios`: the platform value the backend uses for devices and purchases.
final appPlatformProvider = Provider<String>(
  (ref) => defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
);

/// Work to do while the user is still signed in, just before sign-out (e.g. removing
/// this device's push token so it stops receiving the account's notifications).
/// Best effort: a failure here never blocks logging out. Wired in `main()`.
final beforeSignOutProvider = Provider<Future<void> Function()>((ref) => () async {});

/// Local-only cleanup after the server deleted the account (the device's push token and its
/// stored id). Nothing here may call the API: the account no longer exists. Wired in `main()`.
final afterAccountDeletedProvider = Provider<Future<void> Function()>((ref) => () async {});
