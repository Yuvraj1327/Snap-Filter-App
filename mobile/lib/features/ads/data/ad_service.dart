import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../utils/app_logger.dart';
import 'ad_units.dart';

/// A loaded banner. Owns the native ad: call [dispose] when the widget goes away.
abstract interface class BannerHandle {
  Widget get widget;
  double get height;
  void dispose();
}

/// Google Mobile Ads, behind an interface so screens and pacing can be tested.
abstract interface class AdService {
  /// False when ads are off (nothing configured, or consent not given).
  bool get enabled;

  /// Asks for consent where the law requires it, then starts the SDK.
  Future<void> initialize();

  /// Loads a banner of the given [width]. Null if none could be loaded.
  Future<BannerHandle?> loadBanner(int width);

  Future<void> loadInterstitial();

  /// True when the user's region requires an "ad privacy choices" entry in the app's
  /// settings (EEA/UK/some US states). False if ads are off or nothing is required.
  Future<bool> privacyOptionsRequired();

  /// Opens the ad privacy choices form (see [privacyOptionsRequired]).
  Future<void> showPrivacyOptions();

  /// Shows a preloaded interstitial. Returns false if none was ready.
  Future<bool> showInterstitial();
}

/// Used in tests and whenever ads are not available.
class NoAdService implements AdService {
  const NoAdService();

  @override
  bool get enabled => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<BannerHandle?> loadBanner(int width) async => null;

  @override
  Future<void> loadInterstitial() async {}

  @override
  Future<bool> showInterstitial() async => false;

  @override
  Future<bool> privacyOptionsRequired() async => false;

  @override
  Future<void> showPrivacyOptions() async {}
}

class AdMobAdService implements AdService {
  AdMobAdService(this._units);

  final AdUnits _units;
  bool _ready = false;
  InterstitialAd? _interstitial;
  bool _loadingInterstitial = false;

  @override
  bool get enabled => _ready && _units.hasAny;

  @override
  Future<void> initialize() async {
    if (_ready || !_units.hasAny) return;
    try {
      // Consent first (EEA/UK/US-state rules). Ads are only requested once allowed.
      await _gatherConsent();
      if (!await ConsentInformation.instance.canRequestAds()) {
        AppLogger.error('Ads are off: consent does not allow ad requests.');
        return;
      }
      await MobileAds.instance.initialize();
      _ready = true;
    } on Object catch (e, st) {
      AppLogger.error('Google Mobile Ads could not start', e, st);
    }
  }

  Future<void> _gatherConsent() async {
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () async {
        try {
          await ConsentForm.loadAndShowConsentFormIfRequired((FormError? e) {
            if (e != null) AppLogger.error('Consent form: ${e.message}');
          });
        } finally {
          if (!done.isCompleted) done.complete();
        }
      },
      (FormError e) {
        AppLogger.error('Consent info update failed: ${e.message}');
        if (!done.isCompleted) done.complete();
      },
    );
    await done.future.timeout(const Duration(seconds: 20), onTimeout: () {});
  }

  @override
  Future<BannerHandle?> loadBanner(int width) async {
    final unit = _units.banner;
    if (!enabled || unit == null) return null;
    final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width) ?? AdSize.banner;
    final loaded = Completer<BannerHandle?>();
    late final BannerAd ad;
    ad = BannerAd(
      adUnitId: unit,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (!loaded.isCompleted) loaded.complete(_AdMobBanner(ad, size.height.toDouble()));
        },
        onAdFailedToLoad: (failed, error) {
          AppLogger.error('Banner failed to load: ${error.message}');
          failed.dispose();
          if (!loaded.isCompleted) loaded.complete(null);
        },
      ),
    );
    await ad.load();
    return loaded.future;
  }

  @override
  Future<bool> privacyOptionsRequired() async {
    if (!_ready) return false;
    try {
      return await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } on Object catch (e) {
      AppLogger.error('Could not read the ad privacy options status', e);
      return false;
    }
  }

  @override
  Future<void> showPrivacyOptions() async {
    try {
      await ConsentForm.showPrivacyOptionsForm((FormError? e) {
        if (e != null) AppLogger.error('Privacy options form: ${e.message}');
      });
    } on Object catch (e) {
      AppLogger.error('Could not open the ad privacy options', e);
    }
  }

  @override
  Future<void> loadInterstitial() async {
    final unit = _units.interstitial;
    if (!enabled || unit == null || _interstitial != null || _loadingInterstitial) return;
    _loadingInterstitial = true;
    final done = Completer<void>();
    await InterstitialAd.load(
      adUnitId: unit,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitial = ad;
          done.complete();
        },
        onAdFailedToLoad: (error) {
          AppLogger.error('Interstitial failed to load: ${error.message}');
          done.complete();
        },
      ),
    );
    await done.future;
    _loadingInterstitial = false;
  }

  @override
  Future<bool> showInterstitial() async {
    final ad = _interstitial;
    if (ad == null) return false;
    _interstitial = null;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        unawaited(loadInterstitial()); // line up the next one
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        AppLogger.error('Interstitial failed to show: ${error.message}');
        ad.dispose();
        unawaited(loadInterstitial());
      },
    );
    await ad.show();
    return true;
  }
}

class _AdMobBanner implements BannerHandle {
  _AdMobBanner(this._ad, this.height);

  final BannerAd _ad;

  @override
  final double height;

  @override
  Widget get widget => AdWidget(ad: _ad);

  @override
  void dispose() => _ad.dispose();
}
