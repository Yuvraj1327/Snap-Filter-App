import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/notifications/application/inbox_providers.dart';
import 'package:snap_filter_app/features/notifications/application/push_controller.dart';
import 'package:snap_filter_app/features/notifications/data/device_store.dart';
import 'package:snap_filter_app/features/notifications/data/push_service.dart';
import 'package:snap_filter_app/features/notifications/presentation/notifications_screen.dart';

import '../support/fakes.dart';
import '../support/step7_fakes.dart';

Map<String, dynamic> inboxItem(String id, {bool read = false, String title = 'New filters'}) => {
      'id': id,
      'title': title,
      'body': 'Body of $id',
      'created_at': '2026-12-09T10:00:00Z',
      'read_at': read ? '2026-12-09T11:00:00Z' : null,
      'is_read': read,
    };

Map<String, dynamic> inboxPage(List<Map<String, dynamic>> items) => {
      'items': items,
      'total': items.length,
      'page': 1,
      'page_size': 50,
      'unread_count': items.where((i) => i['is_read'] == false).length,
    };

void main() {
  late ApiHarness api;
  late FakePushService push;
  late InMemoryDeviceStore devices;
  late List<Map<String, dynamic>> inbox;
  late List<Map<String, dynamic>> deviceBodies;
  late List<String> readCalls;
  int registerStatus = 201;

  setUp(() {
    api = ApiHarness();
    push = FakePushService();
    devices = InMemoryDeviceStore();
    inbox = [];
    deviceBodies = [];
    readCalls = [];
    registerStatus = 201;
    api.routes({
      'POST /devices': (o) {
        deviceBodies.add(Map<String, dynamic>.from(o.data as Map));
        if (registerStatus != 201) {
          return jsonResponse(registerStatus, errorBody('x', 'failed'));
        }
        return jsonResponse(201, {
          'id': 'dev-1',
          'platform': 'android',
          'created_at': '2026-12-10T10:00:00Z',
          'updated_at': '2026-12-10T10:00:00Z',
        });
      },
      'PUT /devices/dev-1': (o) {
        deviceBodies.add({'put': (o.data as Map)['push_token']});
        return jsonResponse(200, {
          'id': 'dev-1',
          'platform': 'android',
          'created_at': '2026-12-10T10:00:00Z',
          'updated_at': '2026-12-10T10:00:00Z',
        });
      },
      'DELETE /devices/dev-1': (_) => ResponseBody.fromString('', 204),
      'GET /notifications': (_) => jsonResponse(200, inboxPage(inbox)),
    });
    api.adapter.handler = _withReadRoute(api.adapter.handler, readCalls);
  });

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      ...signedInOverrides(api),
      pushServiceProvider.overrideWithValue(push),
      deviceStoreProvider.overrideWithValue(devices),
      appPlatformProvider.overrideWithValue('android'),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<ProviderContainer> signedIn() async {
    final c = container();
    c.read(authControllerProvider);
    await pumpEventQueue();
    return c;
  }

  PushState state(ProviderContainer c) => c.read(pushControllerProvider);
  PushController ctl(ProviderContainer c) => c.read(pushControllerProvider.notifier);

  group('push registration', () {
    test('a build without Firebase settings says push is not configured and registers nothing', () async {
      final c = ProviderContainer(overrides: [
        ...signedInOverrides(api),
        pushServiceProvider.overrideWithValue(const UnconfiguredPushService()),
      ]);
      addTearDown(c.dispose);
      expect(c.read(pushControllerProvider).status, PushStatus.notConfigured);
      await c.read(pushControllerProvider.notifier).start();
      await c.read(pushControllerProvider.notifier).enable();
      expect(c.read(pushControllerProvider).status, PushStatus.notConfigured);
      expect(deviceBodies, isEmpty);
    });

    test('nothing is registered before the user has been asked', () async {
      final c = await signedIn();
      await ctl(c).start();
      expect(state(c).status, PushStatus.off);
      expect(push.requests, 0);
      expect(deviceBodies, isEmpty);
    });

    test('turning notifications on asks permission, then registers the token with the backend', () async {
      final c = await signedIn();
      await ctl(c).enable();
      expect(push.requests, 1);
      expect(deviceBodies.single, {'platform': 'android', 'push_token': 'fcm-token-1'});
      expect(devices.readDeviceId(), 'dev-1');
      expect(state(c).status, PushStatus.enabled);
    });

    test('refusing the permission registers nothing and offers system settings', () async {
      push.onRequest = PushPermission.denied;
      final c = await signedIn();
      await ctl(c).enable();
      expect(state(c).status, PushStatus.denied);
      expect(deviceBodies, isEmpty);
    });

    test('already-granted permission re-registers silently at sign-in', () async {
      push.current = PushPermission.granted;
      final c = await signedIn();
      await ctl(c).start();
      expect(push.requests, 0, reason: 'no prompt when already granted');
      expect(state(c).status, PushStatus.enabled);
      expect(deviceBodies, hasLength(1));
    });

    test('a denied permission found at start is remembered, not re-prompted', () async {
      push.current = PushPermission.denied;
      final c = await signedIn();
      await ctl(c).start();
      expect(state(c).status, PushStatus.denied);
      expect(push.requests, 0);
    });

    test('no token available is a failure, not a fake success', () async {
      push.currentToken = null;
      final c = await signedIn();
      await ctl(c).enable();
      expect(state(c).status, PushStatus.failed);
      expect(deviceBodies, isEmpty);
    });

    test('a backend rejection is a failure, not a fake success', () async {
      registerStatus = 500;
      final c = await signedIn();
      await ctl(c).enable();
      expect(state(c).status, PushStatus.failed);
    });

    test('a refreshed token is sent to the existing device record', () async {
      final c = await signedIn();
      await ctl(c).enable();
      push.refreshes.add('fcm-token-2');
      await pumpEventQueue();
      expect(deviceBodies.last, {'put': 'fcm-token-2'});
    });

    test('a refreshed token for a record the backend lost registers again', () async {
      final c = await signedIn();
      await ctl(c).enable();
      deviceBodies.clear();
      await devices.writeDeviceId('gone');
      api.routes({
        'PUT /devices/gone': (_) => jsonResponse(404, errorBody('device_not_found', 'x')),
        'POST /devices': (o) {
          deviceBodies.add(Map<String, dynamic>.from(o.data as Map));
          return jsonResponse(201, {
            'id': 'dev-2',
            'platform': 'android',
            'created_at': '2026-12-10T10:00:00Z',
            'updated_at': '2026-12-10T10:00:00Z',
          });
        },
      });
      push.currentToken = 'fcm-token-3';
      push.refreshes.add('fcm-token-3');
      await pumpEventQueue();
      expect(deviceBodies.single['push_token'], 'fcm-token-3');
      expect(devices.readDeviceId(), 'dev-2');
    });

    test('token refreshes are ignored while push is off', () async {
      final c = await signedIn();
      await ctl(c).start();
      push.refreshes.add('fcm-token-9');
      await pumpEventQueue();
      expect(deviceBodies, isEmpty);
    });
  });

  group('logout', () {
    test('removes the device from the backend and drops the token', () async {
      final c = await signedIn();
      await ctl(c).enable();
      await ctl(c).unregisterDevice();
      expect(api.calls, contains('DELETE /devices/dev-1'));
      expect(devices.readDeviceId(), isNull);
      expect(push.deleted, 1);
      expect(state(c).status, PushStatus.off);
    });

    test('a backend failure does not stop the token being dropped', () async {
      final c = await signedIn();
      await ctl(c).enable();
      api.routes({'DELETE /devices/dev-1': (_) => jsonResponse(500, errorBody('x', 'y'))});
      await ctl(c).unregisterDevice();
      expect(devices.readDeviceId(), isNull);
      expect(push.deleted, 1);
    });

    test('with no registered device only the local token is dropped', () async {
      final c = await signedIn();
      await ctl(c).unregisterDevice();
      expect(api.calls.where((x) => x.startsWith('DELETE')), isEmpty);
      expect(push.deleted, 1);
    });

    test('signing out runs the cleanup before the session ends', () async {
      final order = <String>[];
      final c = ProviderContainer(overrides: [
        ...signedInOverrides(api),
        pushServiceProvider.overrideWithValue(push),
        deviceStoreProvider.overrideWithValue(devices),
        beforeSignOutProvider.overrideWith((ref) => () async => order.add('cleanup:${api.auth.hasSession}')),
      ]);
      addTearDown(c.dispose);
      c.read(authControllerProvider);
      await pumpEventQueue();
      await c.read(authControllerProvider.notifier).signOut();
      expect(order, ['cleanup:true'], reason: 'cleanup ran while the token still worked');
      expect(api.auth.hasSession, isFalse);
    });

    test('a failing cleanup never blocks logging out', () async {
      final c = ProviderContainer(overrides: [
        ...signedInOverrides(api),
        beforeSignOutProvider.overrideWith((ref) => () async => throw StateError('boom')),
      ]);
      addTearDown(c.dispose);
      c.read(authControllerProvider);
      await pumpEventQueue();
      await c.read(authControllerProvider.notifier).signOut();
      expect(api.auth.hasSession, isFalse);
    });
  });

  group('receiving', () {
    test('a message while the app is open is surfaced for an in-app banner', () async {
      final c = await signedIn();
      c.read(pushControllerProvider);
      push.foregroundController.add(const PushMessageEvent(notificationId: 'n1', title: 'Hi', body: 'There'));
      await pumpEventQueue();
      expect(state(c).incoming?.notificationId, 'n1');
      ctl(c).clearIncoming();
      expect(state(c).incoming, isNull);
    });

    test('tapping a notification is surfaced for navigation', () async {
      final c = await signedIn();
      c.read(pushControllerProvider);
      push.openedController.add(const PushMessageEvent(notificationId: 'n2'));
      await pumpEventQueue();
      expect(state(c).opened?.notificationId, 'n2');
    });

    test('the notification that launched the app is picked up once', () async {
      push.launch = const PushMessageEvent(notificationId: 'n3');
      final c = await signedIn();
      await ctl(c).start();
      expect(state(c).opened?.notificationId, 'n3');
      ctl(c).clearOpened();
      await ctl(c).start();
      expect(state(c).opened, isNull);
    });

    test('messages are ignored when nobody is signed in', () async {
      final c = container();
      api.auth.hasSession = false;
      c.read(authControllerProvider);
      await pumpEventQueue();
      c.read(pushControllerProvider);
      push.foregroundController.add(const PushMessageEvent(notificationId: 'n1'));
      await pumpEventQueue();
      expect(state(c).incoming, isNull);
    });
  });

  group('NotificationsScreen', () {
    Future<void> pump(WidgetTester tester, {String? openId}) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...signedInOverrides(api),
          pushServiceProvider.overrideWithValue(push),
          deviceStoreProvider.overrideWithValue(devices),
          appPlatformProvider.overrideWithValue('android'),
        ],
        child: MaterialApp(home: NotificationsScreen(openId: openId)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('lists notifications with the unread count', (tester) async {
      inbox = [inboxItem('a'), inboxItem('b', read: true, title: 'Old news')];
      await pump(tester);
      expect(find.text('New filters'), findsOneWidget);
      expect(find.text('Old news'), findsOneWidget);
      expect(find.text('1 unread'), findsOneWidget);
    });

    testWidgets('empty inbox is explained', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('inbox-empty')), findsOneWidget);
    });

    testWidgets('tapping an unread notification marks it read on the backend', (tester) async {
      inbox = [inboxItem('a')];
      await pump(tester);
      await tester.tap(find.byKey(const Key('inbox-a')));
      await tester.pumpAndSettle();
      expect(readCalls, ['a']);
    });

    testWidgets('arriving from a tapped notification marks that one read', (tester) async {
      inbox = [inboxItem('a')];
      await pump(tester, openId: 'a');
      expect(readCalls, ['a']);
    });

    testWidgets('inbox failure offers retry', (tester) async {
      api.routes({'GET /notifications': (_) => jsonResponse(500, errorBody('x', 'y'))});
      api.adapter.handler = _withReadRoute(api.adapter.handler, readCalls);
      await pump(tester);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('push card: before the user is asked it offers to turn on', (tester) async {
      await pump(tester);
      // default FakePushService is configured; switch to unconfigured below
      expect(find.byKey(const Key('push-status-off')), findsOneWidget);
    });

    testWidgets('push card: Turn on notifications requests permission and registers', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('push-enable')));
      await tester.pumpAndSettle();
      expect(push.requests, 1);
      expect(find.byKey(const Key('push-status-enabled')), findsOneWidget);
      expect(deviceBodies, hasLength(1));
    });

    testWidgets('push card: a refused permission points to system settings', (tester) async {
      push.onRequest = PushPermission.denied;
      await pump(tester);
      await tester.tap(find.byKey(const Key('push-enable')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('push-status-denied')), findsOneWidget);
      expect(find.byKey(const Key('push-open-settings')), findsOneWidget);
    });

    testWidgets('push card: without Firebase there is no enable button and nothing is claimed', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: signedInOverrides(api),
        child: const MaterialApp(home: NotificationsScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('push-status-notConfigured')), findsOneWidget);
      expect(find.byKey(const Key('push-enable')), findsNothing);
      expect(find.text('Push notifications are not set up in this build.'), findsOneWidget);
    });
  });

  test('inboxProvider parses unread count and items', () async {
    inbox = [inboxItem('a'), inboxItem('b', read: true)];
    final c = await signedIn();
    final page = await c.read(inboxProvider.future);
    expect(page.items, hasLength(2));
    expect(page.unreadCount, 1);
    expect(page.items.last.isRead, isTrue);
  });
}

/// Adds `POST /notifications/{id}/read` (204) on top of an existing handler.
Handler _withReadRoute(Handler inner, List<String> readCalls) {
  return (o) {
    final m = RegExp(r'/notifications/([^/]+)/read$').firstMatch(o.uri.path);
    if (o.method == 'POST' && m != null) {
      readCalls.add(m.group(1)!);
      return ResponseBody.fromString('', 204);
    }
    return inner(o);
  };
}
