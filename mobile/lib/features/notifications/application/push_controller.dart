import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/providers/providers.dart';
import '../../../utils/app_logger.dart';
import '../data/device_store.dart';
import '../data/notification_repository.dart';
import '../data/push_service.dart';

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(ref.watch(apiClientProvider)),
);

/// The push provider. `main()` replaces this with the Firebase-backed service once
/// Firebase has started; without Firebase settings it stays "not configured".
final pushServiceProvider = Provider<PushService>((ref) => const UnconfiguredPushService());

final deviceStoreProvider = Provider<DeviceStore>((ref) => InMemoryDeviceStore());

enum PushStatus {
  /// This build has no Firebase settings: push cannot work.
  notConfigured,

  /// Not registered: permission not asked yet.
  off,

  /// The user refused the system permission (only the system settings can undo it).
  denied,
  registering,

  /// The device token is registered with the backend.
  enabled,

  /// Permission is granted but registration failed (offline, no token, ...).
  failed,
}

class PushState {
  const PushState({
    this.status = PushStatus.off,
    this.incoming,
    this.opened,
    this.eventSeq = 0,
  });

  final PushStatus status;

  /// A message that arrived while the app was open (for an in-app banner).
  final PushMessageEvent? incoming;

  /// A notification the user tapped (to navigate to it).
  final PushMessageEvent? opened;

  final int eventSeq;

  PushState copyWith({
    PushStatus? status,
    PushMessageEvent? incoming,
    PushMessageEvent? opened,
    bool clearIncoming = false,
    bool clearOpened = false,
    int? eventSeq,
  }) =>
      PushState(
        status: status ?? this.status,
        incoming: clearIncoming ? null : (incoming ?? this.incoming),
        opened: clearOpened ? null : (opened ?? this.opened),
        eventSeq: eventSeq ?? this.eventSeq,
      );
}

final pushControllerProvider = NotifierProvider<PushController, PushState>(PushController.new);

/// Push registration for the signed-in account.
///
/// Nothing is registered without the user's permission, and nothing is claimed as
/// delivered: [PushStatus.enabled] only means the backend holds this device's token.
class PushController extends Notifier<PushState> {
  final _subs = <StreamSubscription<Object?>>[];
  bool _launchChecked = false;

  PushService get _push => ref.read(pushServiceProvider);
  DeviceStore get _devices => ref.read(deviceStoreProvider);
  NotificationRepository get _repo => ref.read(notificationRepositoryProvider);

  @override
  PushState build() {
    final push = ref.watch(pushServiceProvider);
    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
      _subs.clear();
    });
    if (!push.isConfigured) return const PushState(status: PushStatus.notConfigured);

    _subs
      ..add(push.tokenRefreshes.listen(_onTokenRefresh))
      ..add(push.foreground.listen((m) {
        if (_signedIn) state = state.copyWith(incoming: m, eventSeq: state.eventSeq + 1);
      }))
      ..add(push.opened.listen((m) {
        if (_signedIn) state = state.copyWith(opened: m, eventSeq: state.eventSeq + 1);
      }));
    return const PushState();
  }

  bool get _signedIn => ref.read(authControllerProvider).isAuthenticated;

  /// Called once the user is signed in: re-registers when permission was already
  /// granted (tokens can change) and picks up a notification that launched the app.
  Future<void> start() async {
    if (!_push.isConfigured) return;
    try {
      final permission = await _push.permission();
      switch (permission) {
        case PushPermission.granted:
          await _register();
        case PushPermission.denied:
          state = state.copyWith(status: PushStatus.denied);
        case PushPermission.notDetermined:
          state = state.copyWith(status: PushStatus.off);
      }
      if (!_launchChecked) {
        _launchChecked = true;
        final launch = await _push.launchMessage();
        if (launch != null) state = state.copyWith(opened: launch, eventSeq: state.eventSeq + 1);
      }
    } on Object catch (e, st) {
      AppLogger.error('Push start failed', e, st);
    }
  }

  /// The user chose to turn notifications on: ask for permission, then register.
  Future<void> enable() async {
    if (!_push.isConfigured) return;
    state = state.copyWith(status: PushStatus.registering);
    try {
      final permission = await _push.requestPermission();
      if (permission == PushPermission.granted) {
        await _register();
      } else {
        state = state.copyWith(
          status: permission == PushPermission.denied ? PushStatus.denied : PushStatus.off,
        );
      }
    } on Object catch (e, st) {
      AppLogger.error('Enabling push failed', e, st);
      state = state.copyWith(status: PushStatus.failed);
    }
  }

  Future<void> _register() async {
    state = state.copyWith(status: PushStatus.registering);
    try {
      final token = await _push.token();
      if (token == null || token.isEmpty) {
        state = state.copyWith(status: PushStatus.failed);
        return;
      }
      final id = await _repo.registerDevice(
        platform: ref.read(appPlatformProvider),
        pushToken: token,
      );
      await _devices.writeDeviceId(id);
      state = state.copyWith(status: PushStatus.enabled);
    } on AppException catch (e) {
      AppLogger.error('Device registration rejected', e);
      state = state.copyWith(status: PushStatus.failed);
    } on Object catch (e, st) {
      AppLogger.error('Device registration failed', e, st);
      state = state.copyWith(status: PushStatus.failed);
    }
  }

  Future<void> _onTokenRefresh(String token) async {
    if (!_signedIn || state.status != PushStatus.enabled) return;
    try {
      final id = _devices.readDeviceId();
      if (id == null) {
        await _register();
        return;
      }
      try {
        await _repo.updateDeviceToken(deviceId: id, pushToken: token);
      } on AppException catch (e) {
        // The record is gone (404) or the token already belongs to this account (409).
        if (e.statusCode == 404 || e.statusCode == 409) {
          await _register();
        } else {
          rethrow;
        }
      }
    } on Object catch (e, st) {
      AppLogger.error('Push token refresh could not be sent', e, st);
    }
  }

  /// Logout: stop this device receiving the account's notifications. Best effort.
  Future<void> unregisterDevice() async {
    final id = _devices.readDeviceId();
    try {
      if (id != null) await _repo.removeDevice(id);
    } on Object catch (e) {
      AppLogger.error('Could not remove the device record', e);
    }
    await _devices.writeDeviceId(null);
    try {
      if (_push.isConfigured) await _push.deleteToken();
    } on Object catch (e) {
      AppLogger.error('Could not delete the push token', e);
    }
    if (_push.isConfigured) state = const PushState();
  }

  /// After the account was deleted on the server: forget this device locally. The server rows
  /// are already gone, so nothing here may call the API.
  Future<void> forgetDevice() async {
    await _devices.writeDeviceId(null);
    try {
      if (_push.isConfigured) await _push.deleteToken();
    } on Object catch (e) {
      AppLogger.error('Could not delete the push token', e);
    }
    if (_push.isConfigured) state = const PushState();
  }

  void clearIncoming() => state = state.copyWith(clearIncoming: true);

  void clearOpened() => state = state.copyWith(clearOpened: true);
}
