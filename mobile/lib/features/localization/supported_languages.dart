import 'dart:ui';

/// A language the app is translated into.
///
/// To add a language: create `lib/l10n/app_<code>.arb` with the same keys as
/// `app_en.arb`, run `flutter gen-l10n`, and add one entry here. Nothing else changes.
class AppLanguage {
  const AppLanguage({required this.code, required this.nativeName, required this.englishName});

  final String code;

  /// Shown in the language's own script, so people can find theirs.
  final String nativeName;
  final String englishName;

  Locale get locale => Locale(code);
}

const List<AppLanguage> supportedLanguages = [
  AppLanguage(code: 'en', nativeName: 'English', englishName: 'English'),
  AppLanguage(code: 'hi', nativeName: 'हिन्दी', englishName: 'Hindi'),
];

AppLanguage? languageForCode(String? code) {
  for (final l in supportedLanguages) {
    if (l.code == code) return l;
  }
  return null;
}
