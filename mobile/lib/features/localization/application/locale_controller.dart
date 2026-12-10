import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../../utils/app_logger.dart';
import '../data/locale_store.dart';
import '../supported_languages.dart';

/// Overridden in `main()` with the real store (and in tests).
final localeStoreProvider = Provider<LocaleStore>(
  (ref) => throw UnimplementedError('localeStoreProvider must be overridden'),
);

/// The language the app UI uses. `null` means "follow the device language".
final localeControllerProvider =
    NotifierProvider<LocaleController, Locale?>(LocaleController.new);

/// Result of changing language, so the UI can say whether the account was updated.
enum LanguageChange { saved, savedLocallyOnly }

class LocaleController extends Notifier<Locale?> {
  LocaleStore get _store => ref.read(localeStoreProvider);

  @override
  Locale? build() {
    final saved = languageForCode(_store.read());
    return saved?.locale;
  }

  /// The user picked [code] (null = system default). Applies immediately,
  /// remembers it on the device, and stores it on the account when signed in.
  Future<LanguageChange> select(String? code) async {
    final language = languageForCode(code);
    state = language?.locale;
    await _store.write(language?.code);
    return _syncToAccount(language?.code);
  }

  /// After sign-in: if this device has no explicit choice, adopt the language saved
  /// on the account. An explicit choice made on this device wins and is pushed up.
  ///
  /// English is every new account's default, so it says nothing about preference: it
  /// does not override a device language the app already follows.
  Future<void> reconcileWithAccount(String accountLanguageCode) async {
    final local = _store.read();
    if (local == null) {
      final account = languageForCode(accountLanguageCode);
      if (account != null && account.code != 'en') state = account.locale;
      return;
    }
    if (local != accountLanguageCode) await _syncToAccount(local);
  }

  Future<LanguageChange> _syncToAccount(String? code) async {
    // "System default" has no account value; the account keeps its last explicit language.
    final target = code ?? state?.languageCode;
    if (code == null || target == null) return LanguageChange.saved;
    final auth = ref.read(authControllerProvider);
    if (!auth.isAuthenticated) return LanguageChange.saved;
    try {
      await ref.read(authControllerProvider.notifier).updateProfile(languageCode: target);
      return LanguageChange.saved;
    } on Object catch (e) {
      AppLogger.error('Could not save language to the account', e);
      return LanguageChange.savedLocallyOnly;
    }
  }
}
