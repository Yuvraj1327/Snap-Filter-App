import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';

import '../../utils/app_logger.dart';
import 'connectivity_models.dart';

/// How the app finds out whether it can reach New Looks.
///
/// A Wi-Fi or mobile-data indicator is NOT enough (a router without internet, a captive portal and a dead connection all look
/// "connected"), so [probe] asks the backend's own health endpoint; the platform's network type is only used to notice changes
/// quickly and to avoid pointless probes in airplane mode.
abstract interface class ConnectivityService {
  /// One reachability check. Never throws.
  Future<ProbeResult> probe();

  /// The network type the platform reports right now.
  Future<NetworkKind> currentNetwork();

  /// Fires when the platform reports that the network changed (the controller then probes straight away).
  Stream<NetworkKind> get networkChanges;
}

/// The real implementation: `GET <API_BASE_URL>/health` (the backend's liveness endpoint; no token, no user data) on a dedicated
/// Dio with short timeouts, so a hung connection is detected in seconds.
class HttpConnectivityService implements ConnectivityService {
  HttpConnectivityService({
    required String apiBaseUrl,
    Dio? dio,
    Connectivity? connectivity,
    Duration timeout = const Duration(seconds: 4),
  })  : _connectivity = connectivity ?? Connectivity(),
        _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = apiBaseUrl.endsWith('/') ? apiBaseUrl.substring(0, apiBaseUrl.length - 1) : apiBaseUrl
      ..connectTimeout = timeout
      ..receiveTimeout = timeout
      ..sendTimeout = timeout
      ..headers['Accept'] = 'application/json'
      ..validateStatus = (_) => true;
  }

  final Dio _dio;
  final Connectivity _connectivity;

  static NetworkKind kindOf(List<ConnectivityResult> results) {
    if (results.isEmpty || results.every((r) => r == ConnectivityResult.none)) return NetworkKind.none;
    // The unmetered link wins when several are up (Wi-Fi next to mobile data).
    if (results.contains(ConnectivityResult.wifi) || results.contains(ConnectivityResult.ethernet)) return NetworkKind.wifi;
    if (results.contains(ConnectivityResult.mobile)) return NetworkKind.mobile;
    return NetworkKind.other;
  }

  @override
  Future<NetworkKind> currentNetwork() async {
    try {
      return kindOf(await _connectivity.checkConnectivity());
    } on Object catch (e) {
      AppLogger.error('Could not read the network type', e);
      return NetworkKind.unknown;
    }
  }

  @override
  Stream<NetworkKind> get networkChanges => _connectivity.onConnectivityChanged.map(kindOf);

  @override
  Future<ProbeResult> probe() async {
    if (await currentNetwork() == NetworkKind.none) return ProbeResult.noNetwork;
    try {
      final response = await _dio.get<Object?>('/health');
      return isHealthy(response.statusCode, response.data) ? ProbeResult.ok : ProbeResult.serverUnreachable;
    } on Object {
      return ProbeResult.serverUnreachable;
    }
  }

  /// A 200 with `{"status": "ok"}`. A captive portal that answers 200 with an HTML login page must not count as "online".
  static bool isHealthy(int? statusCode, Object? body) =>
      statusCode == 200 && body is Map && body['status'] == 'ok';
}

/// Used where no real network check is wanted (tests, previews): always online.
class AlwaysOnlineConnectivityService implements ConnectivityService {
  const AlwaysOnlineConnectivityService();

  @override
  Future<ProbeResult> probe() async => ProbeResult.ok;

  @override
  Future<NetworkKind> currentNetwork() async => NetworkKind.wifi;

  @override
  Stream<NetworkKind> get networkChanges => const Stream.empty();
}
