import '../../../config/app_config.dart';

/// Which Google AdMob units the app may request.
///
/// Development and staging use Google's public **test** ad units, so real ads are
/// never requested while building or testing. Only a production build
/// (`APP_ENV=prod`) uses the ad units from configuration, and if those are not
/// configured, ads are simply turned off.
class AdUnits {
  const AdUnits({required this.banner, required this.interstitial, required this.isTest});

  /// Google's published sample ad units: https://developers.google.com/admob/android/test-ads
  /// and https://developers.google.com/admob/ios/test-ads
  static const testBannerAndroid = 'ca-app-pub-3940256099942544/6300978111';
  static const testInterstitialAndroid = 'ca-app-pub-3940256099942544/1033173712';
  static const testBannerIos = 'ca-app-pub-3940256099942544/2934735716';
  static const testInterstitialIos = 'ca-app-pub-3940256099942544/4411468910';

  /// Null means "no ad of this kind".
  final String? banner;
  final String? interstitial;
  final bool isTest;

  bool get hasAny => banner != null || interstitial != null;

  factory AdUnits.forConfig(AppConfig config, {required bool isIos}) {
    if (!config.adsEnabled) return const AdUnits(banner: null, interstitial: null, isTest: false);
    if (!config.isProduction) {
      return AdUnits(
        banner: isIos ? testBannerIos : testBannerAndroid,
        interstitial: isIos ? testInterstitialIos : testInterstitialAndroid,
        isTest: true,
      );
    }
    String? pick(String value) => value.trim().isEmpty ? null : value.trim();
    return AdUnits(
      banner: pick(isIos ? config.admobBannerIos : config.admobBannerAndroid),
      interstitial: pick(isIos ? config.admobInterstitialIos : config.admobInterstitialAndroid),
      isTest: false,
    );
  }
}
