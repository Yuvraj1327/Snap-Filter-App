import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/network/api_client.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/core/services/link_launcher.dart';
import 'package:snap_filter_app/core/services/share_service.dart';
import 'package:snap_filter_app/features/ads/data/ad_service.dart';
import 'package:snap_filter_app/features/notifications/data/push_service.dart';
import 'package:snap_filter_app/features/subscription/data/purchase_service.dart';

import 'fakes.dart';

/// A real [ApiClient] whose HTTP layer is a scripted [FakeAdapter].
class ApiHarness {
  ApiHarness({Handler? handler}) {
    adapter = FakeAdapter(
      handler ?? (_) => jsonResponse(200, <String, dynamic>{}),
    );
    auth = FakeAuthRepository(hasSession: true);
    api = ApiClient(
      config: testConfig,
      tokens: auth,
      onSessionExpired: () {},
      dio: Dio()..httpClientAdapter = adapter,
    );
  }

  late final FakeAdapter adapter;
  late final FakeAuthRepository auth;
  late final ApiClient api;

  /// Requests seen, as "METHOD /path".
  List<String> get calls => [
    for (final r in adapter.requests)
      '${r.method} ${r.uri.path.replaceFirst('/api/v1', '')}',
  ];

  /// Routes by "METHOD /path"; anything unmatched is a 404 so mistakes are visible.
  void routes(
    Map<String, FutureOr<ResponseBody> Function(RequestOptions)> table,
  ) {
    adapter.handler = (o) {
      final key = '${o.method} ${o.uri.path.replaceFirst('/api/v1', '')}';
      final h = table[key];
      return h == null
          ? jsonResponse(404, errorBody('not_found', 'No route $key'))
          : h(o);
    };
  }
}

/// Overrides for a signed-in session backed by [harness].
List<Override> signedInOverrides(
  ApiHarness harness, {
  FakeProfileRepository? profiles,
  AppConfig config = testConfig,
}) => [
  appConfigProvider.overrideWithValue(config),
  authRepositoryProvider.overrideWithValue(harness.auth),
  profileRepositoryProvider.overrideWithValue(
    profiles ?? FakeProfileRepository(),
  ),
  apiClientProvider.overrideWithValue(harness.api),
];

class FakeLinkLauncher implements LinkLauncher {
  final opened = <Uri>[];
  bool canOpen = true;

  @override
  Future<bool> open(Uri uri) async {
    if (!canOpen) return false;
    opened.add(uri);
    return true;
  }
}

class FakeShareService implements ShareService {
  final shared = <String>[];
  Object? error;

  @override
  Future<void> shareText(String text, {String? subject}) async {
    if (error != null) throw error!;
    shared.add(text);
  }
}

/// A scriptable store. Push purchases into [updates] to simulate the store.
class FakePurchaseService implements PurchaseService {
  final updates = StreamController<List<StorePurchase>>.broadcast();
  bool available = true;
  List<StoreProduct> products = const [];
  bool buyStarts = true;
  Object? restoreError;
  final bought = <String>[];
  final buyAccountIds = <String?>[];
  final completed = <StorePurchase>[];
  int restoreCalls = 0;

  @override
  Stream<List<StorePurchase>> get purchases => updates.stream;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<List<StoreProduct>> loadProducts(Set<String> productIds) async =>
      products.where((p) => productIds.contains(p.id)).toList();

  @override
  Future<bool> buy(StoreProduct product, {String? accountId}) async {
    bought.add(product.id);
    buyAccountIds.add(accountId);
    return buyStarts;
  }

  @override
  Future<void> restore({String? accountId}) async {
    restoreCalls++;
    if (restoreError != null) throw restoreError!;
  }

  @override
  Future<void> complete(StorePurchase purchase) async =>
      completed.add(purchase);

  void emit(StorePurchase p) => updates.add([p]);
}

class FakePushService implements PushService {
  FakePushService({this.configured = true});

  final bool configured;
  PushPermission current = PushPermission.notDetermined;
  PushPermission onRequest = PushPermission.granted;
  String? currentToken = 'fcm-token-1';
  PushMessageEvent? launch;
  int requests = 0;
  int deleted = 0;
  final refreshes = StreamController<String>.broadcast();
  final foregroundController = StreamController<PushMessageEvent>.broadcast();
  final openedController = StreamController<PushMessageEvent>.broadcast();

  @override
  bool get isConfigured => configured;

  @override
  Future<PushPermission> permission() async => current;

  @override
  Future<PushPermission> requestPermission() async {
    requests++;
    current = onRequest;
    return onRequest;
  }

  @override
  Future<String?> token() async => currentToken;

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;

  @override
  Stream<PushMessageEvent> get foreground => foregroundController.stream;

  @override
  Stream<PushMessageEvent> get opened => openedController.stream;

  @override
  Future<PushMessageEvent?> launchMessage() async {
    final m = launch;
    launch = null;
    return m;
  }

  @override
  Future<void> deleteToken() async => deleted++;
}

class FakeAdService implements AdService {
  FakeAdService({this.isEnabled = true});

  bool isEnabled;
  int initialized = 0;
  int interstitialLoads = 0;
  int interstitialShows = 0;
  bool interstitialReady = true;
  final bannerWidths = <int>[];

  @override
  bool get enabled => isEnabled;

  @override
  Future<void> initialize() async => initialized++;

  @override
  Future<BannerHandle?> loadBanner(int width) async {
    bannerWidths.add(width);
    return null;
  }

  @override
  Future<void> loadInterstitial() async => interstitialLoads++;

  @override
  Future<bool> showInterstitial() async {
    if (!interstitialReady) return false;
    interstitialShows++;
    return true;
  }

  bool privacyOptions = false;
  int privacyOptionsShown = 0;

  @override
  Future<bool> privacyOptionsRequired() async => privacyOptions;

  @override
  Future<void> showPrivacyOptions() async => privacyOptionsShown++;
}
