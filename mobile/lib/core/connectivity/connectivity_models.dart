/// What kind of network the device says it is on. It is only a hint (it never proves the internet works): the app's own
/// health check decides. It is used to avoid spending mobile data on background downloads.
enum NetworkKind { none, wifi, mobile, other, unknown }

/// Result of one reachability probe of the New Looks backend.
enum ProbeResult {
  /// The backend's health endpoint answered correctly: there is a working internet connection to New Looks.
  ok,

  /// The device has no network at all (airplane mode, Wi-Fi and mobile data off).
  noNetwork,

  /// The device reports a network, but the backend did not answer (no internet behind the Wi-Fi, captive portal, a dead
  /// connection, or the server is down).
  serverUnreachable,
}

enum ConnectionStatus {
  /// The first check since the app started has not finished yet.
  checking,
  online,
  offline,
}

class ConnectivityState {
  const ConnectivityState({
    this.status = ConnectionStatus.checking,
    this.reason,
    this.wasOnline = false,
    this.retrying = false,
    this.network = NetworkKind.unknown,
  });

  final ConnectionStatus status;

  /// Why the app is offline (null while online / checking).
  final ProbeResult? reason;

  /// A check has succeeded at least once since the app started. Offline with this set means the connection was LOST while the
  /// app was in use; without it the app never managed to connect (start-up).
  final bool wasOnline;

  /// A check is running while the app is offline (the Retry button shows progress).
  final bool retrying;

  final NetworkKind network;

  bool get isOnline => status == ConnectionStatus.online;
  bool get isOffline => status == ConnectionStatus.offline;

  /// Only unmetered networks: large background downloads wait for these.
  bool get isUnmetered => network == NetworkKind.wifi || network == NetworkKind.other;

  ConnectivityState copyWith({
    ConnectionStatus? status,
    ProbeResult? reason,
    bool clearReason = false,
    bool? wasOnline,
    bool? retrying,
    NetworkKind? network,
  }) =>
      ConnectivityState(
        status: status ?? this.status,
        reason: clearReason ? null : (reason ?? this.reason),
        wasOnline: wasOnline ?? this.wasOnline,
        retrying: retrying ?? this.retrying,
        network: network ?? this.network,
      );
}
