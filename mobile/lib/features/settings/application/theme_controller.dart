import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../../utils/app_logger.dart';
import '../data/preferences_repository.dart';
import '../data/theme_store.dart';

/// Overridden in `main()` with the real store (and in tests).
final themeStoreProvider = Provider<ThemeStore>((ref) => InMemoryThemeStore());

final preferencesRepositoryProvider = Provider<PreferencesRepository>(
  (ref) => PreferencesRepository(ref.watch(apiClientProvider)),
);

/// Result of changing the appearance, so the UI can say whether the account was updated.
enum ThemeChange { saved, savedLocallyOnly }

/// The appearance the whole app uses. A choice is applied at once, remembered on this
/// device (so it survives restarts and works before sign-in) and, when signed in, saved
/// on the account so it follows the user to a new phone.
final themeControllerProvider = NotifierProvider<ThemeController, ThemeMode>(ThemeController.new);

class ThemeController extends Notifier<ThemeMode> {
  ThemeStore get _store => ref.read(themeStoreProvider);

  @override
  ThemeMode build() => _store.read() ?? ThemeMode.system;

  Future<ThemeChange> select(ThemeMode mode) async {
    state = mode;
    await _store.write(mode);
    return _syncToAccount(mode);
  }

  /// After sign-in: a choice already made on this device wins and is pushed to the account;
  /// a device with no choice adopts the account's.
  Future<void> reconcileWithAccount() async {
    if (!ref.read(authControllerProvider).isAuthenticated) return;
    try {
      final account = themeModeFromName((await ref.read(preferencesRepositoryProvider).fetch()).theme);
      final local = _store.read();
      if (local == null) {
        if (account != null && account != state) state = account;
      } else if (local != account) {
        await _syncToAccount(local);
      }
    } on Object catch (e) {
      AppLogger.error('Could not reconcile the appearance with the account', e);
    }
  }

  Future<ThemeChange> _syncToAccount(ThemeMode mode) async {
    if (!ref.read(authControllerProvider).isAuthenticated) return ThemeChange.saved;
    try {
      await ref.read(preferencesRepositoryProvider).update(theme: themeModeName(mode));
      return ThemeChange.saved;
    } on Object catch (e) {
      AppLogger.error('Could not save the appearance to the account', e);
      return ThemeChange.savedLocallyOnly;
    }
  }
}
