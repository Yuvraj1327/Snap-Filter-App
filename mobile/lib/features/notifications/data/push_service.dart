import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../../../config/app_config.dart';
import '../../../utils/app_logger.dart';

enum PushPermission { granted, denied, notDetermined }

/// A push message as the app needs it.
class PushMessageEvent {
  const PushMessageEvent({this.notificationId, this.title, this.body});

  /// The backend's notification id (from the message data), when present.
  final String? notificationId;
  final String? title;
  final String? body;
}

/// The device's push provider (Firebase Cloud Messaging; APNs on iOS goes through it).
/// Behind an interface so the flow can be tested without Firebase.
abstract interface class PushService {
  /// False when the build has no Firebase settings. Nothing push-related works then.
  bool get isConfigured;

  Future<PushPermission> permission();

  /// Shows the system permission prompt when it has not been decided yet.
  Future<PushPermission> requestPermission();

  Future<String?> token();

  Stream<String> get tokenRefreshes;

  /// Messages that arrive while the app is open.
  Stream<PushMessageEvent> get foreground;

  /// The user tapped a notification while the app was in the background.
  Stream<PushMessageEvent> get opened;

  /// The notification that launched the app from a closed state, if any (once).
  Future<PushMessageEvent?> launchMessage();

  /// Invalidates this device's token (used at logout).
  Future<void> deleteToken();
}

/// Used when Firebase is not configured: reports that honestly and does nothing.
class UnconfiguredPushService implements PushService {
  const UnconfiguredPushService();

  @override
  bool get isConfigured => false;

  @override
  Future<PushPermission> permission() async => PushPermission.notDetermined;

  @override
  Future<PushPermission> requestPermission() async => PushPermission.notDetermined;

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream.empty();

  @override
  Stream<PushMessageEvent> get foreground => const Stream.empty();

  @override
  Stream<PushMessageEvent> get opened => const Stream.empty();

  @override
  Future<PushMessageEvent?> launchMessage() async => null;

  @override
  Future<void> deleteToken() async {}
}

PushMessageEvent _event(RemoteMessage m) => PushMessageEvent(
      notificationId: m.data['notification_id'] as String?,
      title: m.notification?.title,
      body: m.notification?.body,
    );

PushPermission _permission(AuthorizationStatus s) => switch (s) {
      AuthorizationStatus.authorized || AuthorizationStatus.provisional => PushPermission.granted,
      AuthorizationStatus.denied ||
      AuthorizationStatus.deniedPermanently =>
        PushPermission.denied,
      AuthorizationStatus.notDetermined => PushPermission.notDetermined,
    };

class FirebasePushService implements PushService {
  FirebasePushService._(this._messaging);

  final FirebaseMessaging _messaging;

  /// Initialises Firebase from the build-time settings. Returns an
  /// [UnconfiguredPushService] if they are missing or Firebase fails to start,
  /// so the app keeps working without push.
  static Future<PushService> create(AppConfig config) async {
    if (!config.hasFirebase) return const UnconfiguredPushService();
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: config.firebaseApiKey,
          appId: config.firebaseAppId,
          messagingSenderId: config.firebaseMessagingSenderId,
          projectId: config.firebaseProjectId,
        ),
      );
      return FirebasePushService._(FirebaseMessaging.instance);
    } on Object catch (e, st) {
      AppLogger.error('Firebase could not be initialised; push is disabled', e, st);
      return const UnconfiguredPushService();
    }
  }

  @override
  bool get isConfigured => true;

  @override
  Future<PushPermission> permission() async =>
      _permission((await _messaging.getNotificationSettings()).authorizationStatus);

  @override
  Future<PushPermission> requestPermission() async =>
      _permission((await _messaging.requestPermission()).authorizationStatus);

  // The backend sends with the FCM HTTP v1 `token` field, which is the classic
  // registration token. firebase_messaging 17 deprecates these calls in favour of
  // register()/onRegistered, but those yield a Firebase Installation ID for a
  // different "direct send" mode, so they are not interchangeable here.
  @override
  // ignore: deprecated_member_use
  Future<String?> token() => _messaging.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;

  @override
  Stream<PushMessageEvent> get foreground => FirebaseMessaging.onMessage.map(_event);

  @override
  Stream<PushMessageEvent> get opened => FirebaseMessaging.onMessageOpenedApp.map(_event);

  @override
  Future<PushMessageEvent?> launchMessage() async {
    final m = await _messaging.getInitialMessage();
    return m == null ? null : _event(m);
  }

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _messaging.deleteToken();
}
