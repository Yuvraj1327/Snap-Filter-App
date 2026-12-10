import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/services/share_service.dart';
import 'package:snap_filter_app/features/referral/data/referral_repository.dart';
import 'package:snap_filter_app/features/referral/presentation/referral_screen.dart';

import '../support/fakes.dart';
import '../support/step7_fakes.dart';

Map<String, dynamic> info({
  String code = 'ABCD1234',
  int total = 0,
  bool was = false,
}) => {'referral_code': code, 'total_referred': total, 'was_referred': was};

Map<String, dynamic> pageOf(List<Map<String, dynamic>> items) => {
  'items': items,
  'total': items.length,
  'page': 1,
  'page_size': 100,
};

void main() {
  late ApiHarness api;
  late FakeShareService share;
  Map<String, dynamic> myInfo = info();
  List<Map<String, dynamic>> history = [];
  Object? applyBody;

  setUp(() {
    api = ApiHarness();
    share = FakeShareService();
    myInfo = info();
    history = [];
    applyBody = null;
    api.routes({
      'GET /referrals/me': (_) => jsonResponse(200, myInfo),
      'GET /referrals/me/history': (_) => jsonResponse(200, pageOf(history)),
      'POST /referrals/validate': (o) =>
          jsonResponse(200, {'valid': (o.data as Map)['code'] == 'GOODCODE'}),
      'POST /referrals/apply': (o) {
        applyBody = o.data;
        final code = (o.data as Map)['code'];
        if (code == 'MINE0000') {
          return jsonResponse(
            400,
            errorBody('self_referral', 'You cannot use your own code.'),
          );
        }
        if (code == 'USED0000') {
          return jsonResponse(
            409,
            errorBody('referral_already_applied', 'Already applied.'),
          );
        }
        if (code != 'GOODCODE') {
          return jsonResponse(
            404,
            errorBody('invalid_referral_code', 'Unknown code.'),
          );
        }
        myInfo = info(was: true);
        return jsonResponse(201, {
          'id': 'r1',
          'referral_code_used': 'GOODCODE',
          'created_at': '2026-12-10T10:00:00Z',
        });
      },
    });
  });

  group('ReferralRepository', () {
    test('reads my code, counts and history from the backend', () async {
      myInfo = info(total: 2);
      history = [
        {'id': 'a', 'created_at': '2026-12-01T10:00:00Z'},
        {'id': 'b', 'created_at': '2026-12-02T10:00:00Z'},
      ];
      final repo = ReferralRepository(api.api);
      final i = await repo.info();
      expect(i.referralCode, 'ABCD1234');
      expect(i.totalReferred, 2);
      expect(i.wasReferred, isFalse);
      expect((await repo.history()).map((e) => e.id), ['a', 'b']);
    });

    test('validate and apply go to the backend, trimmed', () async {
      final repo = ReferralRepository(api.api);
      expect(await repo.validate(' GOODCODE '), isTrue);
      expect(await repo.validate('NOPE'), isFalse);
      await repo.apply(' GOODCODE ');
      expect(applyBody, {'code': 'GOODCODE'});
    });

    test(
      'backend rejections surface as AppException with the backend code',
      () async {
        final repo = ReferralRepository(api.api);
        await expectLater(
          repo.apply('MINE0000'),
          throwsA(
            isA<AppException>().having((e) => e.code, 'code', 'self_referral'),
          ),
        );
        await expectLater(
          repo.apply('USED0000'),
          throwsA(
            isA<AppException>().having(
              (e) => e.code,
              'code',
              'referral_already_applied',
            ),
          ),
        );
        await expectLater(
          repo.apply('WHAT'),
          throwsA(
            isA<AppException>().having(
              (e) => e.code,
              'code',
              'invalid_referral_code',
            ),
          ),
        );
      },
    );
  });

  test('invite link is built only when a base is configured', () {
    expect(referralLink('', 'ABC'), isNull);
    expect(
      referralLink('https://x.test/invite', 'ABC'),
      'https://x.test/invite?code=ABC',
    );
    expect(
      referralLink('https://x.test/invite?src=app', 'ABC'),
      'https://x.test/invite?src=app&code=ABC',
    );
  });

  group('ReferralScreen', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...signedInOverrides(api),
            shareServiceProvider.overrideWithValue(share),
          ],
          child: const MaterialApp(home: ReferralScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows my code and the number of friends who joined', (
      tester,
    ) async {
      myInfo = info(total: 1);
      history = [
        {'id': 'a', 'created_at': '2026-12-01T10:00:00Z'},
      ];
      await pump(tester);
      expect(find.byKey(const Key('referral-code')), findsOneWidget);
      expect(find.text('ABCD1234'), findsOneWidget);
      expect(find.text('1 friend has joined'), findsOneWidget);
      expect(find.text('Friend 1'), findsOneWidget);
      expect(find.text('Joined'), findsOneWidget);
    });

    testWidgets('history is empty-state when nobody joined yet', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const Key('referral-history-empty')), findsOneWidget);
    });

    testWidgets('Copy code puts the code on the clipboard', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pump(tester);
      await tester.tap(find.text('Copy code').first);
      await tester.pump();
      expect(copied, 'ABCD1234');
      expect(find.text('Referral code copied.'), findsOneWidget);
    });

    testWidgets('Share invite hands the code to the system share sheet', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Share invite'));
      await tester.pump();
      expect(share.shared.single, contains('ABCD1234'));
      expect(
        share.shared.single,
        isNot(contains('http')),
        reason: 'no link base configured',
      );
    });

    testWidgets('with a link base configured the invite carries the link', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...signedInOverrides(
              api,
              config: const AppConfig(
                environment: AppEnvironment.dev,
                apiBaseUrl: 'http://api.test',
                supabaseUrl: 'https://project.supabase.test',
                supabaseAnonKey: 'anon-key',
                supportEmail: '',
                websiteUrl: '',
                instagramUrl: '',
                referralLinkBase: 'https://x.test/invite',
              ),
            ),
            shareServiceProvider.overrideWithValue(share),
          ],
          child: const MaterialApp(home: ReferralScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share invite'));
      await tester.pump();
      expect(
        share.shared.single,
        contains('https://x.test/invite?code=ABCD1234'),
      );
    });

    testWidgets(
      'applying a valid code is sent to the backend and then hides the form',
      (tester) async {
        await pump(tester);
        await tester.enterText(find.byType(TextFormField), 'GOODCODE');
        await tester.tap(find.text('Apply code'));
        await tester.pumpAndSettle();
        expect(applyBody, {'code': 'GOODCODE'});
        expect(
          find.byKey(const Key('referral-already-applied')),
          findsOneWidget,
        );
        expect(find.text('Apply code'), findsNothing);
      },
    );

    testWidgets('your own code is refused by the backend and explained', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(find.byType(TextFormField), 'MINE0000');
      await tester.tap(find.text('Apply code'));
      await tester.pumpAndSettle();
      expect(
        find.text('You cannot use your own referral code.'),
        findsOneWidget,
      );
      expect(
        find.text('Apply code'),
        findsOneWidget,
        reason: 'the form stays so another code can be tried',
      );
    });

    testWidgets('a second code is refused and explained', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextFormField), 'USED0000');
      await tester.tap(find.text('Apply code'));
      await tester.pumpAndSettle();
      expect(
        find.text('You have already used a referral code.'),
        findsOneWidget,
      );
    });

    testWidgets('an unknown code is explained', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextFormField), 'WHAT');
      await tester.tap(find.text('Apply code'));
      await tester.pumpAndSettle();
      expect(find.text('This referral code is not valid.'), findsOneWidget);
    });

    testWidgets('an empty code is stopped before any request', (tester) async {
      await pump(tester);
      final before = api.calls.length;
      await tester.tap(find.text('Apply code'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a referral code.'), findsOneWidget);
      expect(api.calls.length, before);
    });

    testWidgets('already referred accounts do not see the apply form', (
      tester,
    ) async {
      myInfo = info(was: true);
      await pump(tester);
      expect(find.byKey(const Key('referral-already-applied')), findsOneWidget);
      expect(find.text('Apply code'), findsNothing);
    });

    testWidgets('a backend failure shows an error with retry', (tester) async {
      api.routes({
        'GET /referrals/me': (_) =>
            jsonResponse(500, errorBody('internal_error', 'x')),
      });
      await pump(tester);
      expect(find.text('Try again'), findsOneWidget);
    });
  });
}
