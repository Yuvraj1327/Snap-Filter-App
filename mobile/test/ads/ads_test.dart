import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/ads/application/ad_controller.dart';
import 'package:snap_filter_app/features/ads/data/ad_service.dart';
import 'package:snap_filter_app/features/ads/data/ad_units.dart';
import 'package:snap_filter_app/features/ads/data/interstitial_policy.dart';
import 'package:snap_filter_app/features/ads/presentation/ad_banner.dart';

import '../support/step7_fakes.dart';

AppConfig config(AppEnvironment env, {
  String bannerA = '',
  String bannerI = '',
  String interA = '',
  String interI = '',
  int every = 3,
  int minutes = 3,
}) =>
    AppConfig(
      environment: env,
      apiBaseUrl: 'http://api.test',
      supabaseUrl: 'https://p.supabase.test',
      supabaseAnonKey: 'k',
      supportEmail: '',
      websiteUrl: '',
      instagramUrl: '',
      admobBannerAndroid: bannerA,
      admobBannerIos: bannerI,
      admobInterstitialAndroid: interA,
      admobInterstitialIos: interI,
      interstitialEveryPhotos: every,
      interstitialMinMinutes: minutes,
    );

void main() {
  test('ADS_ENABLED=false turns every ad off, also the test ads of dev builds', () {
    for (final env in AppEnvironment.values) {
      final base = config(env, bannerA: 'ca-app-pub-REAL/1');
      final c = AppConfig(
        environment: env,
        apiBaseUrl: base.apiBaseUrl,
        supabaseUrl: base.supabaseUrl,
        supabaseAnonKey: base.supabaseAnonKey,
        supportEmail: '',
        websiteUrl: '',
        instagramUrl: '',
        adsEnabled: false,
        admobBannerAndroid: 'ca-app-pub-REAL/1',
      );
      final u = AdUnits.forConfig(c, isIos: false);
      expect(u.hasAny, isFalse);
      expect(createAdService(c, isIos: false), isA<NoAdService>());
    }
  });

  group('AdUnits: test ads outside production, real ones only in production', () {
    test('dev and staging always use Google test units, even if production ids are set', () {
      for (final env in [AppEnvironment.dev, AppEnvironment.staging]) {
        final android = AdUnits.forConfig(
            config(env, bannerA: 'ca-app-pub-REAL/1', interA: 'ca-app-pub-REAL/2'), isIos: false);
        expect(android.isTest, isTrue);
        expect(android.banner, AdUnits.testBannerAndroid);
        expect(android.interstitial, AdUnits.testInterstitialAndroid);
        final ios = AdUnits.forConfig(config(env, bannerI: 'ca-app-pub-REAL/3'), isIos: true);
        expect(ios.banner, AdUnits.testBannerIos);
        expect(ios.interstitial, AdUnits.testInterstitialIos);
      }
    });

    test('the test ids are Google\'s published sample units', () {
      for (final id in [
        AdUnits.testBannerAndroid,
        AdUnits.testInterstitialAndroid,
        AdUnits.testBannerIos,
        AdUnits.testInterstitialIos,
      ]) {
        expect(id, startsWith('ca-app-pub-3940256099942544/'));
      }
    });

    test('production uses the configured units for the platform', () {
      final c = config(AppEnvironment.prod,
          bannerA: 'ca-app-pub-1/10', interA: 'ca-app-pub-1/11', bannerI: 'ca-app-pub-1/20', interI: 'ca-app-pub-1/21');
      final a = AdUnits.forConfig(c, isIos: false);
      expect((a.banner, a.interstitial, a.isTest), ('ca-app-pub-1/10', 'ca-app-pub-1/11', false));
      final i = AdUnits.forConfig(c, isIos: true);
      expect((i.banner, i.interstitial), ('ca-app-pub-1/20', 'ca-app-pub-1/21'));
    });

    test('production without configured units shows no ads (never falls back to test or guessed ids)', () {
      final u = AdUnits.forConfig(config(AppEnvironment.prod), isIos: false);
      expect(u.hasAny, isFalse);
      expect(u.banner, isNull);
      expect(createAdService(config(AppEnvironment.prod), isIos: false), isA<NoAdService>());
    });

    test('production with only a banner configured has no interstitial', () {
      final u = AdUnits.forConfig(config(AppEnvironment.prod, bannerA: 'ca-app-pub-1/10'), isIos: false);
      expect(u.banner, isNotNull);
      expect(u.interstitial, isNull);
    });
  });

  group('InterstitialPolicy', () {
    test('needs enough saved photos first', () {
      final p = InterstitialPolicy(everyPhotos: 3, minInterval: Duration.zero);
      p.recordPhoto();
      p.recordPhoto();
      expect(p.shouldShow, isFalse);
      p.recordPhoto();
      expect(p.shouldShow, isTrue);
    });

    test('then waits for the minimum time between ads', () {
      var now = DateTime(2026, 12, 10, 12);
      final p = InterstitialPolicy(everyPhotos: 1, minInterval: const Duration(minutes: 3), clock: () => now);
      p.recordPhoto();
      expect(p.shouldShow, isTrue);
      p.markShown();
      p.recordPhoto();
      expect(p.shouldShow, isFalse, reason: 'too soon');
      now = now.add(const Duration(minutes: 3));
      expect(p.shouldShow, isTrue);
    });

    test('showing an ad resets the photo count', () {
      final p = InterstitialPolicy(everyPhotos: 2, minInterval: Duration.zero);
      p.recordPhoto();
      p.recordPhoto();
      p.markShown();
      expect(p.shouldShow, isFalse);
    });

    test('everyPhotos <= 0 turns interstitials off', () {
      final p = InterstitialPolicy(everyPhotos: 0, minInterval: Duration.zero);
      for (var i = 0; i < 10; i++) {
        p.recordPhoto();
      }
      expect(p.shouldShow, isFalse);
    });
  });

  group('AdController', () {
    late FakeAdService service;

    ProviderContainer build({int every = 2}) {
      final c = ProviderContainer(overrides: [
        appConfigProvider.overrideWithValue(config(AppEnvironment.dev, every: every, minutes: 0)),
        adServiceProvider.overrideWithValue(service),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    setUp(() => service = FakeAdService());

    test('start initialises the SDK once and preloads an interstitial', () async {
      final c = build();
      await c.read(adControllerProvider.notifier).start();
      await c.read(adControllerProvider.notifier).start();
      expect(service.initialized, 1);
      expect(service.interstitialLoads, 1);
      expect(c.read(adControllerProvider).enabled, isTrue);
    });

    test('nothing is loaded when the SDK is not enabled (no consent / no units)', () async {
      service.isEnabled = false;
      final c = build();
      await c.read(adControllerProvider.notifier).start();
      expect(c.read(adControllerProvider).enabled, isFalse);
      expect(service.interstitialLoads, 0);
      expect(await c.read(adControllerProvider.notifier).maybeShowInterstitial(), isFalse);
    });

    test('an interstitial is shown only after enough photos, and then paced', () async {
      final c = build(every: 2);
      final ads = c.read(adControllerProvider.notifier);
      await ads.start();
      expect(await ads.maybeShowInterstitial(), isFalse, reason: 'no photos yet');
      ads.recordPhotoSaved();
      expect(await ads.maybeShowInterstitial(), isFalse);
      ads.recordPhotoSaved();
      expect(await ads.maybeShowInterstitial(), isTrue);
      expect(service.interstitialShows, 1);
      expect(await ads.maybeShowInterstitial(), isFalse, reason: 'photo count was reset');
    });

    test('no ready ad means nothing is shown and the count is kept', () async {
      service.interstitialReady = false;
      final c = build(every: 1);
      final ads = c.read(adControllerProvider.notifier);
      await ads.start();
      ads.recordPhotoSaved();
      expect(await ads.maybeShowInterstitial(), isFalse);
      service.interstitialReady = true;
      expect(await ads.maybeShowInterstitial(), isTrue);
    });
  });

  group('AdBanner', () {
    testWidgets('takes no space when ads are off or nothing loads', (tester) async {
      final service = FakeAdService(isEnabled: true);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(config(AppEnvironment.dev)),
          adServiceProvider.overrideWithValue(service),
        ],
        child: const MaterialApp(home: Scaffold(body: Text('content'), bottomNavigationBar: AdBanner())),
      ));
      // Disabled until the controller starts.
      await tester.pump();
      expect(service.bannerWidths, isEmpty);
      expect(find.byKey(const Key('ad-banner')), findsNothing);
    });

    testWidgets('requests a banner once enabled, and a failed load leaves nothing behind', (tester) async {
      final service = FakeAdService();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(config(AppEnvironment.dev)),
          adServiceProvider.overrideWithValue(service),
        ],
        child: Consumer(builder: (context, ref, _) {
          return const MaterialApp(home: Scaffold(body: Text('content'), bottomNavigationBar: AdBanner()));
        }),
      ));
      final container = ProviderScope.containerOf(tester.element(find.text('content')));
      await container.read(adControllerProvider.notifier).start();
      await tester.pump();
      await tester.pump();
      expect(service.bannerWidths, hasLength(1));
      expect(find.byKey(const Key('ad-banner')), findsNothing, reason: 'FakeAdService returns no banner');
      expect(tester.takeException(), isNull);
    });
  });
}
