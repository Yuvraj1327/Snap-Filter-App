import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/app_config.dart';
import '../../../core/providers/providers.dart';
import '../../../utils/app_logger.dart';
import '../data/ad_service.dart';
import '../data/ad_units.dart';
import '../data/interstitial_policy.dart';

/// The ads SDK. Inert by default (tests, and builds without ad units); `main()`
/// supplies the real one via [createAdService].
final adServiceProvider = Provider<AdService>((ref) => const NoAdService());

/// The AdMob service for this build: test ad units outside production, configured
/// units in production, and no ads at all when production has none configured.
AdService createAdService(AppConfig config, {required bool isIos}) {
  final units = AdUnits.forConfig(config, isIos: isIos);
  return units.hasAny ? AdMobAdService(units) : const NoAdService();
}

final interstitialPolicyProvider = Provider<InterstitialPolicy>((ref) {
  final config = ref.watch(appConfigProvider);
  return InterstitialPolicy(
    everyPhotos: config.interstitialEveryPhotos,
    minInterval: Duration(minutes: config.interstitialMinMinutes),
  );
});

class AdState {
  const AdState({this.enabled = false});

  /// The SDK started and ads may be shown.
  final bool enabled;
}

final adControllerProvider = NotifierProvider<AdController, AdState>(AdController.new);

/// Starts ads and paces full-screen ones.
///
/// Interstitials are only requested via [maybeShowInterstitial], which the app calls
/// when the user has just *left* the camera. They are never shown while the camera
/// is open or a photo is being captured or saved.
class AdController extends Notifier<AdState> {
  bool _started = false;

  AdService get _service => ref.read(adServiceProvider);
  InterstitialPolicy get _policy => ref.read(interstitialPolicyProvider);

  @override
  AdState build() => const AdState();

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await _service.initialize();
      state = AdState(enabled: _service.enabled);
      if (_service.enabled) await _service.loadInterstitial();
    } on Object catch (e, st) {
      AppLogger.error('Ads failed to start', e, st);
    }
  }

  /// A photo was saved: counts towards the next interstitial.
  void recordPhotoSaved() => _policy.recordPhoto();

  /// Shows an interstitial if the pacing allows and one is ready. Returns whether it was shown.
  Future<bool> maybeShowInterstitial() async {
    if (!state.enabled || !_policy.shouldShow) return false;
    try {
      final shown = await _service.showInterstitial();
      if (shown) _policy.markShown();
      return shown;
    } on Object catch (e, st) {
      AppLogger.error('Interstitial could not be shown', e, st);
      return false;
    }
  }
}
