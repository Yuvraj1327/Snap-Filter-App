import 'dart:async';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/subscription/application/purchase_controller.dart';
import 'package:snap_filter_app/features/subscription/application/subscription_providers.dart';
import 'package:snap_filter_app/features/subscription/data/purchase_service.dart';
import 'package:snap_filter_app/features/subscription/presentation/subscription_screen.dart';

import '../support/fakes.dart';
import '../support/step7_fakes.dart';

Map<String, dynamic> planJson(String id, {String? android = 'monthly_android', String? ios = 'monthly_ios', double price = 199}) => {
      'id': id,
      'name': 'Pro $id',
      'description': 'All filters',
      'price_amount': price,
      'currency_code': 'INR',
      'duration_days': 30,
      'android_product_id': android,
      'ios_product_id': ios,
      'sort_order': 1,
    };

Map<String, dynamic> subJson(String id, {String status = 'active', bool valid = true, String planId = 'p1'}) => {
      'id': id,
      'plan_id': planId,
      'plan_name': 'Pro $planId',
      'status': status,
      'is_valid': valid,
      'source': 'store',
      'platform': 'android',
      'starts_at': '2026-12-01T00:00:00Z',
      'expires_at': '2027-01-01T00:00:00Z',
      'cancelled_at': null,
      'created_at': '2026-12-01T00:00:00Z',
    };

Map<String, dynamic> pageOf(List<Map<String, dynamic>> items) =>
    {'items': items, 'total': items.length, 'page': 1, 'page_size': 100};

StorePurchase purchase(StorePurchaseStatus status, {String product = 'monthly_android', String proof = 'token-abc'}) =>
    StorePurchase(productId: product, status: status, proof: proof);

void main() {
  late ApiHarness api;
  late FakePurchaseService store;
  late List<Map<String, dynamic>> plans;
  late Map<String, dynamic> statusBody;
  late List<Map<String, dynamic>> history;
  late List<Map<String, dynamic>> verifyBodies;
  late FutureOr<ResponseBody> Function() verifyResponse;

  const goodStatus = {'is_subscribed': false, 'subscription': null};

  setUp(() {
    api = ApiHarness();
    store = FakePurchaseService()
      ..products = const [StoreProduct(id: 'monthly_android', title: 'Pro', price: '₹199.00')];
    plans = [planJson('p1')];
    statusBody = Map.of(goodStatus);
    history = [];
    verifyBodies = [];
    verifyResponse = () => jsonResponse(201, subJson('s1'));
    api.routes({
      'GET /subscription-plans': (_) => jsonResponse(200, pageOf(plans)),
      'GET /subscriptions/me/status': (_) => jsonResponse(200, statusBody),
      'GET /subscriptions/me': (_) => jsonResponse(200, pageOf(history)),
      'POST /subscriptions/verify-purchase': (o) {
        verifyBodies.add(Map<String, dynamic>.from(o.data as Map));
        return verifyResponse();
      },
    });
  });

  ProviderContainer container({bool signedIn = true, String platform = 'android'}) {
    api.auth.hasSession = signedIn;
    final c = ProviderContainer(overrides: [
      ...signedInOverrides(api),
      purchaseServiceProvider.overrideWithValue(store),
      appPlatformProvider.overrideWithValue(platform),
      restoreWaitProvider.overrideWithValue(const Duration(milliseconds: 30)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<ProviderContainer> ready({String platform = 'android'}) async {
    final c = container(platform: platform);
    c.read(authControllerProvider);
    await pumpEventQueue();
    c.read(purchaseControllerProvider); // starts listening to the store
    final list = await c.read(subscriptionPlansProvider.future);
    await c.read(purchaseControllerProvider.notifier).loadProducts(list);
    return c;
  }

  PurchaseState state(ProviderContainer c) => c.read(purchaseControllerProvider);

  group('models and repository', () {
    test('plans come from the backend with their configurable product ids', () async {
      final c = await ready();
      final plan = (await c.read(subscriptionPlansProvider.future)).single;
      expect(plan.priceAmount, 199);
      expect(plan.productIdFor('android'), 'monthly_android');
      expect(plan.productIdFor('ios'), 'monthly_ios');
    });

    test('status exposes the current subscription and validity', () async {
      statusBody = {'is_subscribed': true, 'subscription': subJson('s1')};
      final c = await ready();
      final s = await c.read(subscriptionStatusProvider.future);
      expect(s.isSubscribed, isTrue);
      expect(s.subscription?.planName, 'Pro p1');
      expect(s.subscription?.expiresAt, DateTime.utc(2027));
    });
  });

  group('purchase flow', () {
    test('store prices and availability are loaded for the plans', () async {
      final c = await ready();
      expect(state(c).storeAvailable, isTrue);
      expect(state(c).products['monthly_android']?.price, '₹199.00');
    });

    test('an unavailable store is reported', () async {
      store.available = false;
      final c = await ready();
      expect(state(c).storeAvailable, isFalse);
    });

    test('buy starts the store purchase for the platform product, bound to this account', () async {
      final c = await ready();
      final plan = (await c.read(subscriptionPlansProvider.future)).single;
      await c.read(purchaseControllerProvider.notifier).buy(plan);
      expect(store.bought, ['monthly_android']);
      expect(store.buyAccountIds.single, '11111111-1111-1111-1111-111111111111');
      expect(state(c).phase, PurchasePhase.purchasing);
    });

    test('iOS uses the iOS product id', () async {
      store.products = const [StoreProduct(id: 'monthly_ios', title: 'Pro', price: '₹199.00')];
      final c = await ready(platform: 'ios');
      final plan = (await c.read(subscriptionPlansProvider.future)).single;
      await c.read(purchaseControllerProvider.notifier).buy(plan);
      expect(store.bought, ['monthly_ios']);
    });

    test('a plan the store does not sell cannot be bought', () async {
      store.products = const [];
      final c = await ready();
      final plan = (await c.read(subscriptionPlansProvider.future)).single;
      await c.read(purchaseControllerProvider.notifier).buy(plan);
      expect(store.bought, isEmpty);
      expect(state(c).event?.kind, PurchaseEventKind.productUnavailable);
    });

    test('a successful purchase is verified by the backend BEFORE it is acknowledged', () async {
      final c = await ready();
      final plan = (await c.read(subscriptionPlansProvider.future)).single;
      await c.read(purchaseControllerProvider.notifier).buy(plan);

      final order = <String>[];
      final originalHandler = api.adapter.handler;
      api.adapter.handler = (o) {
        if (o.path.contains('verify-purchase')) order.add('verify');
        return originalHandler(o);
      };

      store.emit(purchase(StorePurchaseStatus.purchased));
      await pumpEventQueue();

      expect(verifyBodies.single, {
        'platform': 'android',
        'product_id': 'monthly_android',
        'purchase_token': 'token-abc',
      });
      expect(store.completed, hasLength(1));
      expect(order, ['verify']);
      expect(state(c).event?.kind, PurchaseEventKind.success);
      expect(state(c).phase, PurchasePhase.idle);
    });

    test('the status and history are re-read from the backend after success', () async {
      final c = await ready();
      await c.read(subscriptionStatusProvider.future);
      statusBody = {'is_subscribed': true, 'subscription': subJson('s1')};
      store.emit(purchase(StorePurchaseStatus.purchased));
      await pumpEventQueue();
      expect((await c.read(subscriptionStatusProvider.future)).isSubscribed, isTrue);
    });

    test('client-side success alone never activates anything: backend refusal leaves it inactive', () async {
      verifyResponse = () => jsonResponse(422, errorBody('invalid_purchase', 'Not valid.'));
      final c = await ready();
      store.emit(purchase(StorePurchaseStatus.purchased));
      await pumpEventQueue();
      expect(state(c).event?.kind, PurchaseEventKind.verifyFailed);
      expect((await c.read(subscriptionStatusProvider.future)).isSubscribed, isFalse);
    });

    test('a definite rejection is acknowledged so the store stops re-sending it', () async {
      verifyResponse = () => jsonResponse(409, errorBody('purchase_already_claimed', 'Taken.'));
      await ready().then((c) async {
        store.emit(purchase(StorePurchaseStatus.purchased));
        await pumpEventQueue();
        expect(store.completed, hasLength(1));
        expect(state(c).event?.error?.code, 'purchase_already_claimed');
      });
    });

    test('a temporary backend failure is NOT acknowledged, so it can be retried via Restore', () async {
      verifyResponse = () => jsonResponse(503, errorBody('service_unavailable', 'Try later.'));
      final c = await ready();
      store.emit(purchase(StorePurchaseStatus.purchased));
      await pumpEventQueue();
      expect(store.completed, isEmpty);
      expect(state(c).event?.kind, PurchaseEventKind.verifyFailed);
    });

    test('verification not configured (501) is not acknowledged either', () async {
      verifyResponse = () => jsonResponse(501, errorBody('purchase_verification_not_configured', 'No.'));
      final c = await ready();
      store.emit(purchase(StorePurchaseStatus.purchased));
      await pumpEventQueue();
      expect(store.completed, isEmpty);
      expect(state(c).event?.error?.code, 'purchase_verification_not_configured');
    });

    test('pending payment is announced and nothing is verified or acknowledged', () async {
      final c = await ready();
      store.emit(purchase(StorePurchaseStatus.pending));
      await pumpEventQueue();
      expect(state(c).event?.kind, PurchaseEventKind.pending);
      expect(verifyBodies, isEmpty);
      expect(store.completed, isEmpty);
    });

    test('cancelling is not an error', () async {
      final c = await ready();
      store.emit(purchase(StorePurchaseStatus.canceled));
      await pumpEventQueue();
      expect(state(c).event?.kind, PurchaseEventKind.cancelled);
      expect(verifyBodies, isEmpty);
    });

    test('a store error is reported', () async {
      final c = await ready();
      store.emit(purchase(StorePurchaseStatus.error));
      await pumpEventQueue();
      expect(state(c).event?.kind, PurchaseEventKind.failed);
      expect(verifyBodies, isEmpty);
    });

    test('purchases arriving while signed out are ignored, not verified or acknowledged', () async {
      final c = container(signedIn: false);
      c.read(authControllerProvider);
      await pumpEventQueue();
      c.read(purchaseControllerProvider);
      store.emit(purchase(StorePurchaseStatus.purchased));
      await pumpEventQueue();
      expect(verifyBodies, isEmpty);
      expect(store.completed, isEmpty);
    });

    test('a buy that cannot start is reported', () async {
      store.buyStarts = false;
      final c = await ready();
      final plan = (await c.read(subscriptionPlansProvider.future)).single;
      await c.read(purchaseControllerProvider.notifier).buy(plan);
      expect(state(c).event?.kind, PurchaseEventKind.failed);
      expect(state(c).phase, PurchasePhase.idle);
    });
  });

  group('restore purchases', () {
    test('restored purchases are re-verified with the backend', () async {
      final c = await ready();
      final restore = c.read(purchaseControllerProvider.notifier).restore();
      await restore;
      store.emit(purchase(StorePurchaseStatus.restored));
      await pumpEventQueue();
      expect(store.restoreCalls, 1);
      expect(verifyBodies, hasLength(1));
      expect(state(c).event?.kind, PurchaseEventKind.restoreDone);
    });

    test('nothing to restore is said so after the store stays silent', () async {
      final c = await ready();
      await c.read(purchaseControllerProvider.notifier).restore();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(state(c).event?.kind, PurchaseEventKind.restoreNone);
      expect(state(c).phase, PurchasePhase.idle);
    });

    test('an unavailable store is reported when restoring', () async {
      store.available = false;
      final c = container();
      c.read(authControllerProvider);
      await pumpEventQueue();
      await c.read(purchaseControllerProvider.notifier).restore();
      expect(state(c).event?.kind, PurchaseEventKind.storeUnavailable);
    });
  });

  group('SubscriptionScreen', () {
    Future<void> pump(WidgetTester tester, {String platform = 'android'}) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      api.auth.hasSession = true;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...signedInOverrides(api),
          purchaseServiceProvider.overrideWithValue(store),
          appPlatformProvider.overrideWithValue(platform),
          restoreWaitProvider.overrideWithValue(const Duration(milliseconds: 30)),
        ],
        child: const MaterialApp(home: SubscriptionScreen()),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows plans with the store price (not a hardcoded one)', (tester) async {
      await pump(tester);
      expect(find.text('Pro p1'), findsOneWidget);
      expect(find.text('₹199.00 for 30 days'), findsOneWidget);
      expect(find.byKey(const Key('subscription-none')), findsOneWidget);
      expect(find.byKey(const Key('subscribe-p1')), findsOneWidget);
    });

    testWidgets('falls back to the backend price when the store has no price', (tester) async {
      store.products = const [];
      await pump(tester);
      expect(find.text('199 INR for 30 days'), findsOneWidget);
      expect(find.text('Not available on this device'), findsOneWidget);
      expect(find.byKey(const Key('subscribe-p1')), findsNothing);
    });

    testWidgets('shows the active subscription with its validity date', (tester) async {
      statusBody = {'is_subscribed': true, 'subscription': subJson('s1')};
      history = [subJson('s1')];
      await pump(tester);
      expect(find.byKey(const Key('subscription-active')), findsOneWidget);
      expect(find.textContaining('Pro p1 · valid until'), findsOneWidget);
      expect(find.text('Your plan'), findsOneWidget);
      expect(find.byKey(const Key('history-s1')), findsOneWidget);
    });

    testWidgets('a cancelled-but-valid subscription says until when access lasts', (tester) async {
      statusBody = {'is_subscribed': true, 'subscription': subJson('s1', status: 'cancelled')};
      await pump(tester);
      expect(find.textContaining('cancelled, access until'), findsOneWidget);
    });

    testWidgets('an expired subscription is shown as expired with a hint to resubscribe', (tester) async {
      statusBody = {'is_subscribed': false, 'subscription': null};
      history = [subJson('s0', status: 'expired', valid: false)];
      await pump(tester);
      expect(find.byKey(const Key('subscription-none')), findsOneWidget);
      expect(find.text('Your subscription has expired. Choose a plan to subscribe again.'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
    });

    testWidgets('empty plan list is explained', (tester) async {
      plans = [];
      await pump(tester);
      expect(find.byKey(const Key('plans-empty')), findsOneWidget);
    });

    testWidgets('plan loading failure offers retry', (tester) async {
      api.routes({'GET /subscription-plans': (_) => jsonResponse(500, errorBody('x', 'y'))});
      await pump(tester);
      expect(find.text('Try again'), findsWidgets);
    });

    testWidgets('tapping Subscribe starts the store purchase; success is announced', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('subscribe-p1')));
      await tester.pump();
      expect(store.bought, ['monthly_android']);
      statusBody = {'is_subscribed': true, 'subscription': subJson('s1')};
      store.emit(purchase(StorePurchaseStatus.purchased));
      await tester.pumpAndSettle();
      expect(find.text('Thank you! Your subscription is active.'), findsOneWidget);
      expect(find.byKey(const Key('subscription-active')), findsOneWidget);
    });

    testWidgets('a purchase the backend cannot confirm tells the user how to recover', (tester) async {
      verifyResponse = () => jsonResponse(503, errorBody('service_unavailable', 'later'));
      await pump(tester);
      await tester.tap(find.byKey(const Key('subscribe-p1')));
      await tester.pump();
      store.emit(purchase(StorePurchaseStatus.purchased));
      await tester.pumpAndSettle();
      expect(find.textContaining('tap Restore purchases'), findsOneWidget);
      expect(find.byKey(const Key('subscription-active')), findsNothing);
    });

    testWidgets('Restore purchases works and reports nothing found', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('restore-purchases')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(store.restoreCalls, 1);
      expect(find.text('No purchases to restore.'), findsOneWidget);
    });

    testWidgets('an unavailable store says so', (tester) async {
      store.available = false;
      await pump(tester);
      expect(find.textContaining('store is not available'), findsWidgets);
      expect(find.byKey(const Key('subscribe-p1')), findsNothing);
    });

    testWidgets('store-managed cancellation guidance is shown', (tester) async {
      await pump(tester);
      await tester.scrollUntilVisible(find.textContaining('To cancel or change a subscription'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('To cancel or change a subscription'), findsOneWidget);
    });
  });
}
