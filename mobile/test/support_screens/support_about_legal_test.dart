import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/core/services/link_launcher.dart';
import 'package:snap_filter_app/features/legal/presentation/legal_screen.dart';
import 'package:snap_filter_app/features/support/presentation/about_screen.dart';
import 'package:snap_filter_app/features/support/presentation/support_screen.dart';

import '../support/step7_fakes.dart';

AppConfig cfg({
  String email = '',
  String website = '',
  String instagram = '',
  String support = '',
  String terms = '',
  String privacy = '',
  String company = 'UC App Studio',
}) =>
    AppConfig(
      environment: AppEnvironment.dev,
      apiBaseUrl: 'http://api.test',
      supabaseUrl: 'https://p.supabase.test',
      supabaseAnonKey: 'k',
      supportEmail: email,
      websiteUrl: website,
      instagramUrl: instagram,
      supportUrl: support,
      termsUrl: terms,
      privacyUrl: privacy,
      companyName: company,
    );

void main() {
  late FakeLinkLauncher launcher;
  setUp(() => launcher = FakeLinkLauncher());

  Future<void> pump(WidgetTester tester, Widget screen, AppConfig config) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        linkLauncherProvider.overrideWithValue(launcher),
        appVersionProvider.overrideWith((ref) async => '1.2.3 (45)'),
      ],
      child: MaterialApp(home: screen),
    ));
    await tester.pumpAndSettle();
  }

  group('link helpers', () {
    test('only http(s) URLs with a host are opened', () {
      expect(parseWebUrl('https://example.com/a'), isNotNull);
      expect(parseWebUrl(' http://example.com '), isNotNull);
      expect(parseWebUrl(''), isNull);
      expect(parseWebUrl('javascript:alert(1)'), isNull);
      expect(parseWebUrl('file:///etc/passwd'), isNull);
      expect(parseWebUrl('example.com'), isNull);
    });

    test('mailto links carry an encoded subject', () {
      final u = mailtoUri('help@example.com', subject: 'Snap Filter App support');
      expect(u.scheme, 'mailto');
      expect(u.path, 'help@example.com');
      expect(u.toString(), contains('subject=Snap%20Filter%20App%20support'));
    });
  });

  group('Help & Support', () {
    testWidgets('shows the configured email and website', (tester) async {
      await pump(tester, const SupportScreen(),
          cfg(email: 'help@example.com', support: 'https://support.example.com'));
      expect(find.text('help@example.com'), findsOneWidget);
      expect(find.byKey(const Key('support-site')), findsOneWidget);
    });

    testWidgets('Email us opens the mail app addressed to the support email', (tester) async {
      await pump(tester, const SupportScreen(), cfg(email: 'help@example.com'));
      await tester.tap(find.byKey(const Key('support-email')));
      await tester.pumpAndSettle();
      expect(launcher.opened.single.scheme, 'mailto');
      expect(launcher.opened.single.path, 'help@example.com');
    });

    testWidgets('with no mail app the address is shown instead of failing silently', (tester) async {
      launcher.canOpen = false;
      await pump(tester, const SupportScreen(), cfg(email: 'help@example.com'));
      await tester.tap(find.byKey(const Key('support-email')));
      await tester.pumpAndSettle();
      expect(find.textContaining('No email app is available'), findsOneWidget);
      expect(find.textContaining('help@example.com'), findsWidgets);
    });

    testWidgets('Visit support website opens the configured URL; failure is reported', (tester) async {
      await pump(tester, const SupportScreen(), cfg(support: 'https://support.example.com/help'));
      await tester.tap(find.byKey(const Key('support-site')));
      await tester.pumpAndSettle();
      expect(launcher.opened.single.toString(), 'https://support.example.com/help');

      launcher.canOpen = false;
      await tester.tap(find.byKey(const Key('support-site')));
      await tester.pumpAndSettle();
      expect(find.text('The link could not be opened.'), findsOneWidget);
    });

    testWidgets('copy email puts the address on the clipboard', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pump(tester, const SupportScreen(), cfg(email: 'help@example.com'));
      await tester.tap(find.byKey(const Key('support-copy-email')));
      await tester.pump();
      expect(copied, 'help@example.com');
    });

    testWidgets('nothing configured: says contact details are not provided, offers no dead buttons', (tester) async {
      await pump(tester, const SupportScreen(), cfg());
      expect(find.text('Contact details have not been provided yet.'), findsOneWidget);
      expect(find.byKey(const Key('support-email')), findsNothing);
      expect(find.byKey(const Key('support-site')), findsNothing);
    });

    testWidgets('an invalid website setting is not offered', (tester) async {
      await pump(tester, const SupportScreen(), cfg(email: 'a@b.co', support: 'not a url'));
      expect(find.byKey(const Key('support-site')), findsNothing);
    });
  });

  group('About Us', () {
    testWidgets('shows version, company and the three contact actions', (tester) async {
      await pump(
          tester,
          const AboutScreen(),
          cfg(
              email: 'hi@example.com',
              website: 'https://example.com',
              instagram: 'https://instagram.com/ucapp'));
      expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
      expect(find.text('Developed by UC App Studio'), findsOneWidget);
      expect(find.byKey(const Key('about-email')), findsOneWidget);
      expect(find.byKey(const Key('about-website')), findsOneWidget);
      expect(find.byKey(const Key('about-instagram')), findsOneWidget);
    });

    testWidgets('Email Us, Visit Website and Follow on Instagram open the configured targets', (tester) async {
      await pump(
          tester,
          const AboutScreen(),
          cfg(
              email: 'hi@example.com',
              website: 'https://example.com',
              instagram: 'https://instagram.com/ucapp'));
      await tester.tap(find.byKey(const Key('about-email')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('about-website')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('about-instagram')));
      await tester.pumpAndSettle();
      expect(launcher.opened.map((u) => u.scheme), ['mailto', 'https', 'https']);
      expect(launcher.opened.last.toString(), 'https://instagram.com/ucapp');
    });

    testWidgets('unconfigured contact entries are not shown', (tester) async {
      await pump(tester, const AboutScreen(), cfg());
      expect(find.byKey(const Key('about-email')), findsNothing);
      expect(find.byKey(const Key('about-website')), findsNothing);
      expect(find.byKey(const Key('about-instagram')), findsNothing);
    });

    testWidgets('an unreachable link reports the failure', (tester) async {
      launcher.canOpen = false;
      await pump(tester, const AboutScreen(), cfg(website: 'https://example.com'));
      await tester.tap(find.byKey(const Key('about-website')));
      await tester.pumpAndSettle();
      expect(find.text('The link could not be opened.'), findsOneWidget);
    });
  });

  group('Terms & Privacy', () {
    for (final doc in LegalDocument.values) {
      final isTerms = doc == LegalDocument.terms;
      final title = isTerms ? 'Terms & Conditions' : 'Privacy Policy';

      testWidgets('$title: with no approved URL a placeholder is shown and no legal text is invented',
          (tester) async {
        await pump(tester, LegalScreen(document: doc), cfg());
        expect(find.text(title), findsWidgets);
        expect(find.textContaining('will be published here once the final approved version is provided'),
            findsOneWidget);
        expect(find.text('Read online'), findsNothing);
      });

      testWidgets('$title: with a configured URL it opens the approved document', (tester) async {
        final url = 'https://example.com/${isTerms ? 'terms' : 'privacy'}';
        await pump(tester, LegalScreen(document: doc), cfg(terms: url, privacy: url));
        await tester.tap(find.text('Read online'));
        await tester.pumpAndSettle();
        expect(launcher.opened.single.toString(), url);
      });
    }

    testWidgets('a non-web URL setting is ignored (placeholder stays)', (tester) async {
      await pump(tester, const LegalScreen(document: LegalDocument.terms), cfg(terms: 'javascript:alert(1)'));
      expect(find.text('Read online'), findsNothing);
    });
  });
}
