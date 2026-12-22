import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';
import 'package:snap_filter_app/features/localization/supported_languages.dart';
import 'package:snap_filter_app/features/notifications/application/push_controller.dart';
import 'package:snap_filter_app/l10n/generated/app_localizations.dart';
import 'package:snap_filter_app/app.dart';

import '../support/fakes.dart';
import '../support/step7_fakes.dart';

Map<String, dynamic> _arb(String code) =>
    jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync()) as Map<String, dynamic>;

Set<String> _placeholders(String text) =>
    RegExp(r'\{(\w+)(?=\}|,)').allMatches(text).map((m) => m.group(1)!).toSet();

void main() {
  group('translation files', () {
    test('every supported language has a file with exactly the English keys', () {
      final en = _arb('en').keys.where((k) => !k.startsWith('@')).toSet();
      expect(en, isNotEmpty);
      for (final language in supportedLanguages) {
        final keys = _arb(language.code).keys.where((k) => !k.startsWith('@')).toSet();
        expect(en.difference(keys), isEmpty, reason: '${language.code} is missing keys');
        expect(keys.difference(en), isEmpty, reason: '${language.code} has extra keys');
      }
    });

    test('translations use the same placeholders as English and are never blank', () {
      final en = _arb('en');
      for (final language in supportedLanguages) {
        final other = _arb(language.code);
        for (final key in en.keys.where((k) => !k.startsWith('@'))) {
          final value = other[key] as String;
          expect(value.trim(), isNotEmpty, reason: '${language.code}.$key is blank');
          expect(_placeholders(value), _placeholders(en[key] as String),
              reason: '${language.code}.$key changes placeholders');
        }
      }
    });

    test('every supported language is loadable by the app', () {
      final loadable = AppLocalizations.supportedLocales.map((l) => l.languageCode).toSet();
      expect(loadable, supportedLanguages.map((l) => l.code).toSet());
    });
  });

  group('LocaleController', () {
    late FakeLocaleStore store;
    late ApiHarness api;
    late FakeProfileRepository profiles;

    ProviderContainer build({bool signedIn = false}) {
      api.auth.hasSession = signedIn;
      final c = ProviderContainer(overrides: [
        ...signedInOverrides(api, profiles: profiles),
        localeStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    setUp(() {
      store = FakeLocaleStore();
      api = ApiHarness();
      profiles = FakeProfileRepository();
    });

    test('with nothing saved the app follows the device (no locale forced)', () {
      expect(build().read(localeControllerProvider), isNull);
    });

    test('a saved language is restored on start', () {
      store.saved = 'hi';
      expect(build().read(localeControllerProvider), const Locale('hi'));
    });

    test('an unknown saved code is ignored', () {
      store.saved = 'xx';
      expect(build().read(localeControllerProvider), isNull);
    });

    test('selecting a language applies immediately and is remembered', () async {
      final c = build();
      final result = await c.read(localeControllerProvider.notifier).select('hi');
      expect(c.read(localeControllerProvider), const Locale('hi'));
      expect(store.saved, 'hi');
      expect(result, LanguageChange.saved);
    });

    test('choosing System default clears the saved choice', () async {
      store.saved = 'hi';
      final c = build();
      await c.read(localeControllerProvider.notifier).select(null);
      expect(c.read(localeControllerProvider), isNull);
      expect(store.saved, isNull);
    });

    test('signed in: the choice is saved to the account through FastAPI', () async {
      final c = build(signedIn: true);
      await c.read(authControllerProvider.notifier).refreshProfile();
      // wait for auth to be ready
      c.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await c.read(localeControllerProvider.notifier).select('hi');
      expect(profiles.updates.last['language_code'], 'hi');
    });

    test('an account failure keeps the local choice and says it was not saved', () async {
      final c = build(signedIn: true);
      c.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      profiles.updateError = Exception('offline');
      final result = await c.read(localeControllerProvider.notifier).select('hi');
      expect(result, LanguageChange.savedLocallyOnly);
      expect(c.read(localeControllerProvider), const Locale('hi'));
      expect(store.saved, 'hi');
    });

    test('signed out: nothing is sent anywhere', () async {
      final c = build();
      await c.read(localeControllerProvider.notifier).select('hi');
      expect(profiles.updates, isEmpty);
    });

    test('reconcile: no device choice adopts a non-default account language', () async {
      final c = build();
      await c.read(localeControllerProvider.notifier).reconcileWithAccount('hi');
      expect(c.read(localeControllerProvider), const Locale('hi'));
    });

    test('reconcile: the account default (en) does not override the device language', () async {
      final c = build();
      await c.read(localeControllerProvider.notifier).reconcileWithAccount('en');
      expect(c.read(localeControllerProvider), isNull);
    });

    test('reconcile: an explicit device choice wins over the account', () async {
      store.saved = 'hi';
      final c = build();
      await c.read(localeControllerProvider.notifier).reconcileWithAccount('en');
      expect(c.read(localeControllerProvider), const Locale('hi'));
    });
  });

  group('language switching in the running app', () {
    testWidgets('changing language updates the text at once and persists it', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final store = FakeLocaleStore();
      final auth = FakeAuthRepository(hasSession: true);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          localeStoreProvider.overrideWithValue(store),
          authRepositoryProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
          pushServiceProvider.overrideWithValue(FakePushService(configured: false)),
        ],
        child: const SnapFilterApp(),
      ));
      await tester.pumpAndSettle();

      // Home in English.
      expect(find.text('Explore'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-language')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('language-hi')));
      await tester.pumpAndSettle();

      final hi = lookupAppLocalizations(const Locale('hi'));
      expect(find.text(hi.languageTitle), findsWidgets);
      expect(store.saved, 'hi');

      // Back on Home the text is Hindi.
      await tester.tap(find.byType(BackButton)); // language page -> Settings
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-home'))); // Settings is a bar tab now
      await tester.pumpAndSettle();
      expect(find.text(hi.homeNavExplore), findsOneWidget);
      expect(find.text('Explore'), findsNothing);
    });

    testWidgets('a saved language is used when the app starts', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(testConfig),
          localeStoreProvider.overrideWithValue(FakeLocaleStore('hi')),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
        ],
        child: const SnapFilterApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.text(lookupAppLocalizations(const Locale('hi')).authLogIn), findsWidgets);
    });
  });
}
