import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connectivity_models.dart';
import 'connectivity_service.dart';

/// The platform / real-backend implementation. Overridden in `main()`; the default never touches the network (tests).
final connectivityServiceProvider = Provider<ConnectivityService>((ref) => const AlwaysOnlineConnectivityService());

/// How often the controller re-checks. Zero disables the timer (tests drive checks by hand).
class ConnectivityTiming {
  const ConnectivityTiming({
    this.whileOnline = const Duration(seconds: 25),
    this.whileOffline = const Duration(seconds: 3),
    this.confirmDelay = const Duration(milliseconds: 1200),
    this.minRetryFeedback = const Duration(milliseconds: 600),
  });

  /// A quiet check while everything works (detects a dead connection the platform does not report).
  final Duration whileOnline;

  /// How often the offline screen tries again by itself.
  final Duration whileOffline;

  /// Wait before the second probe that confirms a failure (one slow response must not blank the app).
  final Duration confirmDelay;

  /// The Retry button shows its spinner for at least this long, so a tap always visibly does something.
  final Duration minRetryFeedback;

  static const none = ConnectivityTiming(
    whileOnline: Duration.zero,
    whileOffline: Duration.zero,
    confirmDelay: Duration.zero,
    minRetryFeedback: Duration.zero,
  );
}

final connectivityTimingProvider = Provider<ConnectivityTiming>((ref) => const ConnectivityTiming());

/// Single source of truth for "can the app reach New Looks right now".
///
/// * Verified, not assumed: every decision comes from [ConnectivityService.probe] (the backend health endpoint).
/// * Hysteresis: while online, one failed probe is confirmed by a second one before the app is declared offline. Coming back is
///   immediate on the first success.
/// * It never touches the camera, the router or the auth session; it only publishes a state, so losing and regaining the
///   connection cannot re-initialise anything.
class ConnectivityController extends Notifier<ConnectivityState> {
  late ConnectivityService _service;
  late ConnectivityTiming _timing;
  Timer? _timer;
  StreamSubscription<NetworkKind>? _changes;
  bool _checking = false;
  bool _disposed = false;

  @override
  ConnectivityState build() {
    _service = ref.watch(connectivityServiceProvider);
    _timing = ref.watch(connectivityTimingProvider);
    _disposed = false;
    _changes = _service.networkChanges.listen(_onNetworkChanged, onError: (Object _) {});
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
      unawaited(_changes?.cancel());
    });
    // Start the first check after build, so state is assigned only once the notifier exists.
    Future<void>.microtask(check);
    return const ConnectivityState();
  }

  void _onNetworkChanged(NetworkKind kind) {
    if (_disposed) return;
    state = state.copyWith(network: kind);
    // The platform says something changed: find out what it means for New Looks right now.
    unawaited(check());
  }

  /// The app came back to the foreground: a connection may have dropped or returned meanwhile.
  void onResumed() => unawaited(check());

  /// The Retry button.
  Future<void> retry() => check(userInitiated: true);

  /// One verified check. Overlapping calls share the running one.
  Future<void> check({bool userInitiated = false}) async {
    if (_disposed || _checking) return;
    _checking = true;
    _timer?.cancel();
    final started = DateTime.now();
    try {
      if (state.isOffline) state = state.copyWith(retrying: true);
      var result = await _service.probe();
      if (result != ProbeResult.ok && state.status != ConnectionStatus.offline) {
        // Not offline yet: confirm before blanking the app. At start-up an airplane-mode answer needs no confirmation.
        final instant = state.status == ConnectionStatus.checking && result == ProbeResult.noNetwork;
        if (!instant) {
          if (_timing.confirmDelay > Duration.zero) await Future<void>.delayed(_timing.confirmDelay);
          if (_disposed) return;
          result = await _service.probe();
        }
      }
      if (_disposed) return;
      if (userInitiated && _timing.minRetryFeedback > Duration.zero) {
        final left = _timing.minRetryFeedback - DateTime.now().difference(started);
        if (left > Duration.zero) await Future<void>.delayed(left);
        if (_disposed) return;
      }
      final network = await _service.currentNetwork();
      if (_disposed) return;
      state = result == ProbeResult.ok
          ? state.copyWith(status: ConnectionStatus.online, clearReason: true, wasOnline: true, retrying: false, network: network)
          : state.copyWith(status: ConnectionStatus.offline, reason: result, retrying: false, network: network);
    } finally {
      _checking = false;
      if (!_disposed) _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    final wait = state.isOffline ? _timing.whileOffline : _timing.whileOnline;
    if (wait <= Duration.zero) return;
    _timer = Timer(wait, () => unawaited(check()));
  }
}

final connectivityControllerProvider = NotifierProvider<ConnectivityController, ConnectivityState>(ConnectivityController.new);
