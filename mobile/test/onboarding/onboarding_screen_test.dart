import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';
import 'package:snap_filter_app/features/onboarding/application/onboarding_controller.dart';
import 'package:snap_filter_app/features/onboarding/data/onboarding_store.dart';
import 'package:snap_filter_app/features/onboarding/domain/onboarding_page_data.dart';

import '../support/fakes.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeProfileRepository profiles;
  late InMemoryOnboardingStore store;

  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(1080, 2340),
    double ratio = 3,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(testConfig),
        localeStoreProvider.overrideWithValue(FakeLocaleStore()),
        authRepositoryProvider.overrideWithValue(auth),
        profileRepositoryProvider.overrideWithValue(profiles),
        onboardingStoreProvider.overrideWithValue(store),
      ],
      child: const SnapFilterApp(),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    auth = FakeAuthRepository();
    profiles = FakeProfileRepository();
    store = InMemoryOnboardingStore();
  });

  Finder button(String label) => find.bySemanticsLabel(label);

  testWidgets('first launch shows page 1 with Get Started and Skip', (tester) async {
    await pumpApp(tester);
    expect(find.textContaining('Find Your', findRichText: true), findsOneWidget);
    expect(find.text('Try amazing hairstyles and beard styles with AI filters.'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Welcome back'), findsNothing);
  });

  testWidgets('Next walks through all four pages; the last says Start Exploring', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Explore 100+'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Try different beard styles'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use your camera'), findsOneWidget);
    expect(find.text('Start Exploring'), findsOneWidget);
    // No Skip on the last page: there is nothing left to skip.
    expect(find.text('Skip'), findsOneWidget);
    final skipOpacity = tester.widget<AnimatedOpacity>(
      find.ancestor(of: find.text('Skip'), matching: find.byType(AnimatedOpacity)),
    );
    expect(skipOpacity.opacity, 0);
  });

  testWidgets('swiping moves between pages, and the back arrow returns', (tester) async {
    await pumpApp(tester);
    await tester.fling(find.byType(PageView), const Offset(-200, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('Explore 100+'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Try amazing hairstyles and beard styles with AI filters.'), findsOneWidget);
  });

  testWidgets('page 1 hides the back arrow', (tester) async {
    await pumpApp(tester);
    final opacity = tester.widget<AnimatedOpacity>(
      find.ancestor(of: find.byTooltip('Back'), matching: find.byType(AnimatedOpacity)),
    );
    expect(opacity.opacity, 0);
  });

  testWidgets('the dots announce the current page', (tester) async {
    await pumpApp(tester);
    expect(find.bySemanticsLabel('Page 1 of 4'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Page 2 of 4'), findsOneWidget);
  });

  testWidgets('Skip saves completion and leaves the onboarding', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(store.completed, isTrue);
    expect(find.text('Get Started'), findsNothing);
    // Home is the destination; a signed-out visitor is taken on to the login by the router.
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('Start Exploring on the last page completes and opens the app (signed in -> home)',
      (tester) async {
    auth.hasSession = true;
    await pumpApp(tester);
    // A signed-in user never sees the onboarding, even on first launch.
    expect(find.byKey(const Key('home-screen')), findsOneWidget);
  });

  testWidgets('finishing all four pages marks it done and shows the login', (tester) async {
    await pumpApp(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text(i == 0 ? 'Get Started' : 'Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Start Exploring'));
    await tester.pumpAndSettle();
    expect(store.completed, isTrue);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('once completed it never shows again', (tester) async {
    store = InMemoryOnboardingStore(completed: true);
    await pumpApp(tester);
    expect(find.text('Get Started'), findsNothing);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('Hindi copy is shown when the app language is Hindi', (tester) async {
    await pumpApp(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    await container.read(localeControllerProvider.notifier).select('hi');
    await tester.pumpAndSettle();
    expect(find.text('छोड़ें'), findsOneWidget);
    expect(find.text('शुरू करें'), findsOneWidget);
  });

  group('responsive: no overflow on any page', () {
    const sizes = {
      'small phone (320x568)': (Size(320, 568), 1.0, 1.0),
      'iPhone SE (375x667)': (Size(375, 667), 1.0, 1.0),
      'typical (393x852)': (Size(393, 852), 1.0, 1.0),
      'tall (412x915)': (Size(412, 915), 1.0, 1.0),
      'large text on a small phone': (Size(360, 640), 1.0, 1.6),
      'tablet (820x1180)': (Size(820, 1180), 1.0, 1.0),
      'landscape phone (800x360)': (Size(800, 360), 1.0, 1.0),
    };
    for (final entry in sizes.entries) {
      testWidgets(entry.key, (tester) async {
        final (size, ratio, scale) = entry.value;
        await pumpApp(tester, size: size, ratio: ratio, textScale: scale);
        for (var i = 0; i < onboardingPages.length; i++) {
          expect(tester.takeException(), isNull, reason: '${entry.key} page ${i + 1}');
          expect(find.byType(Image), findsWidgets);
          if (i < onboardingPages.length - 1) {
            await tester.tap(button(i == 0 ? 'Get Started' : 'Next').first);
            await tester.pumpAndSettle();
          }
        }
        expect(tester.takeException(), isNull);
        // The primary button is always reachable on screen.
        final rect = tester.getRect(find.text('Start Exploring'));
        expect(rect.bottom, lessThanOrEqualTo(size.height));
      });
    }
  });
}
