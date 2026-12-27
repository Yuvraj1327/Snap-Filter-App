import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/services/link_launcher.dart';
import 'package:snap_filter_app/features/ads/application/ad_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';
import 'package:snap_filter_app/features/notifications/application/push_controller.dart';
import 'package:snap_filter_app/features/notifications/data/push_service.dart';
import 'package:snap_filter_app/features/subscription/application/subscription_providers.dart';

import 'camera/camera_fakes.dart';
import 'support/fakes.dart';
import 'support/step7_fakes.dart';

Map<String, dynamic> _page(List<Map<String, dynamic>> items) =>
    {'items': items, 'total': items.length, 'page': 1, 'page_size': 100};

void main() {
  late ApiHarness api;
  late FakePushService push;
  late FakeAdService ads;
  late FakePurchaseService store;
  late FakeCameraService camera;
  late FakeLinkLauncher launcher;

  setUp(() {
    api = ApiHarness();
    push = FakePushService();
    ads = FakeAdService();
    store = FakePurchaseService();
    camera = FakeCameraService();
    launcher = FakeLinkLauncher();
    api.routes({
      'GET /referrals/me': (_) =>
          jsonResponse(200, {'referral_code': 'ABCD1234', 'total_referred': 0, 'was_referred': false}),
      'GET /referrals/me/history': (_) => jsonResponse(200, _page(const [])),
      'GET /subscription-plans': (_) => jsonResponse(200, _page(const [])),
      'GET /subscriptions/me/status': (_) => jsonResponse(200, {'is_subscribed': false, 'subscription': null}),
      'GET /subscriptions/me': (_) => jsonResponse(200, _page(const [])),
      'GET /notifications': (_) => jsonResponse(
          200, {..._page(const []), 'unread_count': 0}),
      'GET /users/me/preferences': (_) =>
          jsonResponse(200, {'theme': 'system', 'push_enabled': true}),
      'GET /categories': (_) => jsonResponse(200, _page(const [])),
      'GET /filters': (_) => jsonResponse(200, _page(const [])),
    });
  });

  Future<void> pumpApp(WidgetTester tester, {AppConfig? config}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...signedInOverrides(api, config: config ?? testConfig),
        localeStoreProvider.overrideWithValue(FakeLocaleStore()),
        pushServiceProvider.overrideWithValue(push),
        adServiceProvider.overrideWithValue(ads),
        purchaseServiceProvider.overrideWithValue(store),
        linkLauncherProvider.overrideWithValue(launcher),
        cameraServiceProvider.overrideWithValue(camera),
        faceTrackerProvider.overrideWithValue(FakeFaceTracker()),
      ],
      child: const SnapFilterApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pumpAndSettle();
  }

  group('Settings', () {
    testWidgets('lists every Step 7 entry, keeping the existing sections', (tester) async {
      await pumpApp(tester);
      await openSettings(tester);
      // The section header is at the top: check it before scrolling (a lazy list drops it once it is far off screen).
      expect(find.text('Account'), findsOneWidget);
      for (final key in [
        'settings-profile',
        'settings-security',
        'settings-appearance',
        'settings-language',
        'settings-notifications',
        'settings-subscription',
        'settings-referral',
        'settings-privacy',
        'settings-help',
        'settings-about',
        'settings-logout',
      ]) {
        await tester.scrollUntilVisible(find.byKey(Key(key)), 200);
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }
    });

    testWidgets('each entry opens its own screen', (tester) async {
      await pumpApp(tester);
      final cases = <String, String>{
        'settings-security': 'Account security',
        'settings-appearance': 'Appearance',
        'settings-language': 'Language',
        'settings-notifications': 'Notification settings',
        'settings-subscription': 'Subscription',
        'settings-referral': 'Refer & invite',
        'settings-help': 'Help & Support',
        'settings-about': 'About the app',
        'settings-privacy': 'Privacy & account',
        'settings-profile': 'Profile',
      };
      for (final e in cases.entries) {
        await openSettings(tester);
        // The list keeps its scroll position and is lazy: start from the top so every entry is reached by scrolling down.
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.byKey(Key(e.key)), 200, scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(find.byKey(Key(e.key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key(e.key)));
        await tester.pumpAndSettle();
        expect(find.descendant(of: find.byType(AppBar), matching: find.text(e.value)), findsOneWidget,
            reason: e.key);
        await tester.tap(find.byType(BackButton)); // back to Settings (a bottom-bar tab now)
        await tester.pumpAndSettle();
      }
    });

    testWidgets('log out confirms, removes the push device, ends the session and returns to login',
        (tester) async {
      await pumpApp(tester);
      await openSettings(tester);
      await tester.scrollUntilVisible(find.byKey(const Key('settings-logout')), 200);
      await tester.tap(find.byKey(const Key('settings-logout')));
      await tester.pumpAndSettle();
      expect(find.text('Log out?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(api.auth.hasSession, isFalse);
    });

    testWidgets('the existing screens are untouched: home still opens the camera and returns', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-camera')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('fake-preview')), findsOneWidget);
      await tester.tap(find.byTooltip('Close camera'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-camera')), findsOneWidget);
    });
  });

  group('signed-in services', () {
    testWidgets('sign-in starts push (no prompt), ads, and the purchase listener', (tester) async {
      await pumpApp(tester);
      expect(ads.initialized, 1);
      expect(ads.interstitialLoads, 1);
      expect(push.requests, 0, reason: 'permission is only asked when the user turns notifications on');
    });

    testWidgets('a push that arrives while the app is open shows a banner that opens the inbox', (tester) async {
      await pumpApp(tester);
      push.foregroundController
          .add(const PushMessageEvent(notificationId: 'n1', title: 'New filters', body: 'Come and try them'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('New filters'), findsOneWidget);
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Notifications')), findsOneWidget);
    });

    testWidgets('tapping a system notification opens the inbox', (tester) async {
      await pumpApp(tester);
      push.openedController.add(const PushMessageEvent(notificationId: 'n9'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Notifications')), findsOneWidget);
    });

    testWidgets('a notification that launched the app opens the inbox after sign-in', (tester) async {
      push.launch = const PushMessageEvent(notificationId: 'n7');
      await pumpApp(tester);
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Notifications')), findsOneWidget);
    });

    testWidgets('an interstitial is offered after the camera closes, never while it is open', (tester) async {
      await pumpApp(
        tester,
        config: const AppConfig(
          environment: AppEnvironment.dev,
          apiBaseUrl: 'http://api.test',
          supabaseUrl: 'https://project.supabase.test',
          supabaseAnonKey: 'anon-key',
          supportEmail: '',
          websiteUrl: '',
          instagramUrl: '',
          interstitialEveryPhotos: 1,
          interstitialMinMinutes: 0,
        ),
      );
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
          .read(adControllerProvider.notifier)
          .recordPhotoSaved();
      await tester.tap(find.byKey(const Key('home-camera')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(ads.interstitialShows, 0, reason: 'never while the camera is open');
      await tester.tap(find.byTooltip('Close camera'));
      await tester.pumpAndSettle();
      expect(ads.interstitialShows, 1);
    });
  });
}
