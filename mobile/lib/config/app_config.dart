/// Centralised, build-time application configuration.
///
/// Values are injected with `--dart-define-from-file=.env` (see `.env.example`)
/// and read through `String.fromEnvironment`. Nothing here is a secret:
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
    this.admobBannerAndroid = '',
    this.admobBannerIos = '',
    this.admobInterstitialAndroid = '',
    this.admobInterstitialIos = '',
    this.interstitialEveryPhotos = 3,
    this.interstitialMinMinutes = 3,
  });

  /// Reads the compile-time `--dart-define` values.
  factory AppConfig.fromEnvironment() => AppConfig(
        environment: AppEnvironment.parse(
          const String.fromEnvironment('APP_ENV', defaultValue: 'dev'),
        ),
        apiBaseUrl: const String.fromEnvironment('API_BASE_URL'),
        supabaseUrl: const String.fromEnvironment('SUPABASE_URL'),
        supabaseAnonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
        supportEmail: const String.fromEnvironment('SUPPORT_EMAIL'),
        websiteUrl: const String.fromEnvironment('WEBSITE_URL'),
        instagramUrl: const String.fromEnvironment('INSTAGRAM_URL'),
        authRedirectUrl: const String.fromEnvironment('AUTH_REDIRECT_URL'),
        companyName: const String.fromEnvironment('COMPANY_NAME', defaultValue: 'UC App Studio'),
        supportUrl: const String.fromEnvironment('SUPPORT_URL'),
        termsUrl: const String.fromEnvironment('TERMS_URL'),
        privacyUrl: const String.fromEnvironment('PRIVACY_URL'),
        referralLinkBase: const String.fromEnvironment('REFERRAL_LINK_BASE'),
        firebaseApiKey: const String.fromEnvironment('FIREBASE_API_KEY'),
        firebaseAppId: const String.fromEnvironment('FIREBASE_APP_ID'),
        firebaseMessagingSenderId: const String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
        firebaseProjectId: const String.fromEnvironment('FIREBASE_PROJECT_ID'),
        admobBannerAndroid: const String.fromEnvironment('ADMOB_BANNER_ANDROID'),
        admobBannerIos: const String.fromEnvironment('ADMOB_BANNER_IOS'),
        admobInterstitialAndroid: const String.fromEnvironment('ADMOB_INTERSTITIAL_ANDROID'),
        admobInterstitialIos: const String.fromEnvironment('ADMOB_INTERSTITIAL_IOS'),
        interstitialEveryPhotos:
            const int.fromEnvironment('ADS_INTERSTITIAL_EVERY_PHOTOS', defaultValue: 3),
        interstitialMinMinutes:
            const int.fromEnvironment('ADS_INTERSTITIAL_MIN_MINUTES', defaultValue: 3),
      );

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
