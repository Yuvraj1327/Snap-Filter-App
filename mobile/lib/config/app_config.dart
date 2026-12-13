/// Centralised, build-time application configuration.
///
/// Values are injected with `--dart-define-from-file=.env` (see `.env.example`)
/// and read through `String.fromEnvironment`. For local development a plain `flutter run` also works:
/// a debug run falls back to the linked `.env` (see `env_file.dart`). Nothing here is a secret:
/// only the Supabase **anon** key may ever be present in the app. The Supabase
/// service-role key must never be added to the mobile client.
library;

enum AppEnvironment {
  dev,
  staging,
  prod;

  static AppEnvironment parse(String value) => AppEnvironment.values.firstWhere(
        (e) => e.name == value.toLowerCase(),
        orElse: () => AppEnvironment.dev,
      );
}

class AppConfig {
  const AppConfig({
    required this.environment,
    required this.apiBaseUrl,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.supportEmail,
    required this.websiteUrl,
    required this.instagramUrl,
    this.authRedirectUrl = '',
    this.companyName = 'UC App Studio',
    this.supportUrl = '',
    this.termsUrl = '',
    this.privacyUrl = '',
    this.referralLinkBase = '',
    this.firebaseApiKey = '',
    this.firebaseAppId = '',
    this.firebaseMessagingSenderId = '',
    this.firebaseProjectId = '',
    this.adsEnabled = true,
    this.admobBannerAndroid = '',
    this.admobBannerIos = '',
    this.admobInterstitialAndroid = '',
    this.admobInterstitialIos = '',
    this.interstitialEveryPhotos = 3,
    this.interstitialMinMinutes = 3,
  });

  /// Reads the compile-time `--dart-define` values.
  ///
  /// [fallback] holds values from a local `.env` (see `env_file.dart`). A `--dart-define` always wins;
  /// the fallback only fills in what no define provided, so a plain `flutter run` works in development.
  factory AppConfig.fromEnvironment({Map<String, String> fallback = const {}}) {
    String pick(String define, String key, [String orElse = '']) =>
        define.isNotEmpty ? define : (fallback[key] ?? orElse);
    int pickInt(String define, String key, int orElse) =>
        int.tryParse(define) ?? int.tryParse(fallback[key] ?? '') ?? orElse;

    return AppConfig(
      environment: AppEnvironment.parse(pick(const String.fromEnvironment('APP_ENV'), 'APP_ENV', 'dev')),
      apiBaseUrl: pick(const String.fromEnvironment('API_BASE_URL'), 'API_BASE_URL'),
      supabaseUrl: pick(const String.fromEnvironment('SUPABASE_URL'), 'SUPABASE_URL'),
      supabaseAnonKey: pick(const String.fromEnvironment('SUPABASE_ANON_KEY'), 'SUPABASE_ANON_KEY'),
      supportEmail: pick(const String.fromEnvironment('SUPPORT_EMAIL'), 'SUPPORT_EMAIL'),
      websiteUrl: pick(const String.fromEnvironment('WEBSITE_URL'), 'WEBSITE_URL'),
      instagramUrl: pick(const String.fromEnvironment('INSTAGRAM_URL'), 'INSTAGRAM_URL'),
      authRedirectUrl: pick(const String.fromEnvironment('AUTH_REDIRECT_URL'), 'AUTH_REDIRECT_URL'),
      companyName: pick(const String.fromEnvironment('COMPANY_NAME'), 'COMPANY_NAME', 'UC App Studio'),
      supportUrl: pick(const String.fromEnvironment('SUPPORT_URL'), 'SUPPORT_URL'),
      termsUrl: pick(const String.fromEnvironment('TERMS_URL'), 'TERMS_URL'),
      privacyUrl: pick(const String.fromEnvironment('PRIVACY_URL'), 'PRIVACY_URL'),
      referralLinkBase: pick(const String.fromEnvironment('REFERRAL_LINK_BASE'), 'REFERRAL_LINK_BASE'),
      firebaseApiKey: pick(const String.fromEnvironment('FIREBASE_API_KEY'), 'FIREBASE_API_KEY'),
      firebaseAppId: pick(const String.fromEnvironment('FIREBASE_APP_ID'), 'FIREBASE_APP_ID'),
      firebaseMessagingSenderId: pick(const String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'), 'FIREBASE_MESSAGING_SENDER_ID'),
      firebaseProjectId: pick(const String.fromEnvironment('FIREBASE_PROJECT_ID'), 'FIREBASE_PROJECT_ID'),
      adsEnabled: pick(const String.fromEnvironment('ADS_ENABLED'), 'ADS_ENABLED', 'true').toLowerCase() != 'false',
      admobBannerAndroid: pick(const String.fromEnvironment('ADMOB_BANNER_ANDROID'), 'ADMOB_BANNER_ANDROID'),
      admobBannerIos: pick(const String.fromEnvironment('ADMOB_BANNER_IOS'), 'ADMOB_BANNER_IOS'),
      admobInterstitialAndroid: pick(const String.fromEnvironment('ADMOB_INTERSTITIAL_ANDROID'), 'ADMOB_INTERSTITIAL_ANDROID'),
      admobInterstitialIos: pick(const String.fromEnvironment('ADMOB_INTERSTITIAL_IOS'), 'ADMOB_INTERSTITIAL_IOS'),
      interstitialEveryPhotos: pickInt(const String.fromEnvironment('ADS_INTERSTITIAL_EVERY_PHOTOS'), 'ADS_INTERSTITIAL_EVERY_PHOTOS', 3),
      interstitialMinMinutes: pickInt(const String.fromEnvironment('ADS_INTERSTITIAL_MIN_MINUTES'), 'ADS_INTERSTITIAL_MIN_MINUTES', 3),
    );
  }

  final AppEnvironment environment;

  /// FastAPI base URL, without the `/api/v1` suffix.
  final String apiBaseUrl;
  final String supabaseUrl;
  final String supabaseAnonKey;
  final String supportEmail;
  final String websiteUrl;
  final String instagramUrl;

  /// Optional deep link the email-verification link should open (must also be
  /// allow-listed in Supabase Auth). Empty = Supabase's configured Site URL.
  final String authRedirectUrl;

  /// Shown on the About screen.
  final String companyName;

  /// Optional public help/support website.
  final String supportUrl;

  /// Public URLs of the approved legal documents. When empty the app shows a
  /// placeholder instead of any legal text (no policy content is written here).
  final String termsUrl;
  final String privacyUrl;

  /// Base of the invite link, e.g. `https://example.com/invite`. Empty = share the
  /// code only. The code is appended as `?code=`.
  final String referralLinkBase;

  /// Firebase (push) settings from the Firebase console. Public client identifiers,
  /// not secrets. All four must be set, otherwise push is reported as not configured.
  final String firebaseApiKey;
  final String firebaseAppId;
  final String firebaseMessagingSenderId;
  final String firebaseProjectId;

  /// Master switch for ads. `ADS_ENABLED=false` turns every ad off in any environment (also the
  /// test ads of dev/staging builds). Defaults to on.
  final bool adsEnabled;

  /// PRODUCTION AdMob ad unit ids. Only ever used when [isProduction]; every other
  /// environment uses Google's public test units.
  final String admobBannerAndroid;
  final String admobBannerIos;
  final String admobInterstitialAndroid;
  final String admobInterstitialIos;

  /// Interstitial pacing: at most one per this many saved photos and per this many minutes.
  final int interstitialEveryPhotos;
  final int interstitialMinMinutes;

  bool get hasFirebase =>
      firebaseApiKey.isNotEmpty &&
      firebaseAppId.isNotEmpty &&
      firebaseMessagingSenderId.isNotEmpty &&
      firebaseProjectId.isNotEmpty;

  bool get isProduction => environment == AppEnvironment.prod;

  /// Names of required settings that were not provided at build time.
  List<String> get missingRequiredKeys => [
        if (apiBaseUrl.isEmpty) 'API_BASE_URL',
        if (supabaseUrl.isEmpty) 'SUPABASE_URL',
        if (supabaseAnonKey.isEmpty) 'SUPABASE_ANON_KEY',
      ];

  bool get isConfigured => missingRequiredKeys.isEmpty;
}
