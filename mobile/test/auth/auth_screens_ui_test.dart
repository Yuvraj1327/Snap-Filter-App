import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';

import '../support/fakes.dart';

void main() {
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
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      ],
      child: const SnapFilterApp(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('login shows the logo header, the form and no sign-in options the app lacks', (tester) async {
    await pumpApp(tester);
    expect(find.text('New Looks'), findsOneWidget);
    expect(find.textContaining('Find Your New Look'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Email'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Log in'), findsOneWidget);
    // Only email + password exist in this app, so no dead Google / Apple / "forgot password" buttons.
    expect(find.textContaining('Google'), findsNothing);
    expect(find.textContaining('Apple'), findsNothing);
    expect(find.textContaining('Forgot'), findsNothing);
    expect(find.byKey(const Key('login-language')), findsOneWidget);
  });

  testWidgets('the auth screens stay light even when the app is in dark mode', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pumpApp(tester);
    expect(find.byType(Image), findsWidgets, reason: 'the wave background is drawn');
    final context = tester.element(find.text('Welcome back'));
    expect(Theme.of(context).brightness, Brightness.light);
  });

  testWidgets('sign up has its own header, subtitle and a back arrow to login', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Sign up').last);
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('Get started and explore new styles'), findsOneWidget);
    expect(find.text('New Looks'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign up'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('validation still runs before anything is sent', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
  });

  group('responsive: no overflow', () {
    const sizes = {
      'small phone (320x568)': (Size(320, 568), 1.0),
      'iPhone SE (375x667)': (Size(375, 667), 1.0),
      'typical (393x852)': (Size(393, 852), 1.0),
      'large text (360x640)': (Size(360, 640), 1.6),
      'tablet (820x1180)': (Size(820, 1180), 1.0),
      'landscape phone (800x360)': (Size(800, 360), 1.0),
    };
    for (final entry in sizes.entries) {
      testWidgets(entry.key, (tester) async {
        final (size, scale) = entry.value;
        await pumpApp(tester, size: size, ratio: 1, textScale: scale);
        expect(tester.takeException(), isNull, reason: 'login');
        await tester.ensureVisible(find.text('Sign up').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sign up').last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'sign up');
        expect(find.text('Create your account'), findsOneWidget);
        // The whole form can be reached by scrolling.
        await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign up'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
