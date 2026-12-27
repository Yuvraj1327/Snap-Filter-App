import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/connectivity/connectivity_controller.dart';
import 'package:snap_filter_app/core/connectivity/connectivity_models.dart';
import 'package:snap_filter_app/core/connectivity/connectivity_service.dart';
import 'package:snap_filter_app/core/connectivity/presentation/connectivity_gate.dart';
import 'package:snap_filter_app/l10n/generated/app_localizations.dart';

/// A scripted network: each [probe] returns the next queued result (the last one repeats).
class ScriptedConnectivity implements ConnectivityService {
  ScriptedConnectivity([List<ProbeResult> script = const [ProbeResult.ok]]) : _script = [...script];

  final List<ProbeResult> _script;
  final changes = StreamController<NetworkKind>.broadcast();
  int probes = 0;
  NetworkKind network = NetworkKind.wifi;

  void set(ProbeResult result) {
    _script
      ..clear()
      ..add(result);
  }

  @override
  Future<ProbeResult> probe() async {
    probes++;
    return _script.length > 1 ? _script.removeAt(0) : _script.first;
  }

  @override
  Future<NetworkKind> currentNetwork() async => network;

  @override
  Stream<NetworkKind> get networkChanges => changes.stream;
}

class _FakeConnectivity implements Connectivity {
  _FakeConnectivity(this.result);
  List<ConnectivityResult> result;
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => result;
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => const Stream.empty();
}

/// Answers every request with a canned response (or an error), so the real HTTP code runs without a network.
class _CannedAdapter implements HttpClientAdapter {
  _CannedAdapter(this.reply);
  final Future<ResponseBody> Function(RequestOptions) reply;
  final paths = <String>[];
  final headers = <Map<String, dynamic>>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    paths.add(options.uri.toString());
    headers.add(options.headers);
    return reply(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) =>
    ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: ['application/json']});

void main() {
  group('HttpConnectivityService: reachability is verified against the backend health endpoint', () {
    HttpConnectivityService service(_CannedAdapter adapter, {List<ConnectivityResult> network = const [ConnectivityResult.wifi]}) {
      final dio = Dio()..httpClientAdapter = adapter;
      return HttpConnectivityService(apiBaseUrl: 'https://api.example/', dio: dio, connectivity: _FakeConnectivity(network));
    }

    test('GET <base>/health answering {"status":"ok"} is online; no token or user data is sent', () async {
      final adapter = _CannedAdapter((_) async => _json({'status': 'ok'}));
      expect(await service(adapter).probe(), ProbeResult.ok);
      expect(adapter.paths.single, 'https://api.example/health');
      expect(adapter.headers.single.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
    });

    test('a Wi-Fi indicator alone is not enough: a captive portal that answers 200 with a web page is NOT online', () async {
      final adapter = _CannedAdapter((_) async => ResponseBody.fromString('<html>Log in to Wi-Fi</html>', 200, headers: {Headers.contentTypeHeader: ['text/html']}));
      expect(await service(adapter).probe(), ProbeResult.serverUnreachable);
    });

    test('a server error, a refused connection and a timeout are all "cannot reach New Looks"', () async {
      expect(await service(_CannedAdapter((_) async => _json({'detail': 'x'}, 502))).probe(), ProbeResult.serverUnreachable);
      expect(
        await service(_CannedAdapter((o) async => throw DioException.connectionError(requestOptions: o, reason: 'no route'))).probe(),
        ProbeResult.serverUnreachable,
      );
      expect(
        await service(_CannedAdapter((o) async => throw DioException.connectionTimeout(timeout: const Duration(seconds: 4), requestOptions: o))).probe(),
        ProbeResult.serverUnreachable,
      );
    });

    test('with no network at all (airplane mode) nothing is requested', () async {
      final adapter = _CannedAdapter((_) async => _json({'status': 'ok'}));
      expect(await service(adapter, network: const [ConnectivityResult.none]).probe(), ProbeResult.noNetwork);
      expect(adapter.paths, isEmpty);
    });

    test('network kinds: Wi-Fi/ethernet are unmetered, mobile is not, none is none', () {
      expect(HttpConnectivityService.kindOf(const [ConnectivityResult.wifi, ConnectivityResult.mobile]), NetworkKind.wifi);
      expect(HttpConnectivityService.kindOf(const [ConnectivityResult.mobile]), NetworkKind.mobile);
      expect(HttpConnectivityService.kindOf(const [ConnectivityResult.none]), NetworkKind.none);
      expect(HttpConnectivityService.kindOf(const []), NetworkKind.none);
      expect(const ConnectivityState(network: NetworkKind.mobile).isUnmetered, isFalse);
      expect(const ConnectivityState(network: NetworkKind.wifi).isUnmetered, isTrue);
    });
  });

  group('ConnectivityController', () {
    late ScriptedConnectivity net;
    late ProviderContainer container;

    ConnectivityState read() => container.read(connectivityControllerProvider);
    ConnectivityController ctl() => container.read(connectivityControllerProvider.notifier);

    void build(ScriptedConnectivity n) {
      net = n;
      container = ProviderContainer(overrides: [
        connectivityServiceProvider.overrideWithValue(n),
        connectivityTimingProvider.overrideWithValue(ConnectivityTiming.none),
      ]);
      container.listen(connectivityControllerProvider, (_, _) {});
      addTearDown(container.dispose);
    }

    test('starts as "checking", then online when the backend answers', () async {
      build(ScriptedConnectivity());
      expect(read().status, ConnectionStatus.checking);
      await pumpEventQueue();
      expect(read().isOnline, isTrue);
      expect(read().wasOnline, isTrue);
    });

    test('at start-up with no network the app is offline at once, as "never connected" (not "lost")', () async {
      build(ScriptedConnectivity([ProbeResult.noNetwork]));
      await pumpEventQueue();
      expect(read().isOffline, isTrue);
      expect(read().reason, ProbeResult.noNetwork);
      expect(read().wasOnline, isFalse);
      expect(net.probes, 1, reason: 'airplane mode needs no confirmation');
    });

    test('at start-up a backend that does not answer is confirmed once before the app is blocked', () async {
      build(ScriptedConnectivity([ProbeResult.serverUnreachable, ProbeResult.serverUnreachable]));
      await pumpEventQueue();
      expect(read().isOffline, isTrue);
      expect(read().reason, ProbeResult.serverUnreachable);
      expect(net.probes, 2);
    });

    test('one slow or failed probe while online does NOT blank the app (confirmed by a second one)', () async {
      build(ScriptedConnectivity());
      await pumpEventQueue();
      net._script
        ..clear()
        ..addAll([ProbeResult.serverUnreachable, ProbeResult.ok]);
      await ctl().check();
      expect(read().isOnline, isTrue);
    });

    test('a connection that really drops is "lost" (the session was in use), and Retry brings it back', () async {
      build(ScriptedConnectivity());
      await pumpEventQueue();
      net.set(ProbeResult.serverUnreachable);
      await ctl().check();
      expect(read().isOffline, isTrue);
      expect(read().wasOnline, isTrue, reason: 'it was online before, so the wording is "connection lost"');
      net.set(ProbeResult.ok);
      await ctl().retry();
      expect(read().isOnline, isTrue);
      expect(read().retrying, isFalse);
    });

    test('a platform network change triggers an immediate verified check (offline and back)', () async {
      build(ScriptedConnectivity());
      await pumpEventQueue();
      final before = net.probes;
      net.set(ProbeResult.noNetwork);
      net.changes.add(NetworkKind.none);
      await pumpEventQueue();
      expect(net.probes, greaterThan(before));
      expect(read().isOffline, isTrue);
      net.set(ProbeResult.ok);
      net.changes.add(NetworkKind.wifi);
      await pumpEventQueue();
      expect(read().isOnline, isTrue, reason: 'restored automatically, nothing pressed');
    });

    test('automatic re-checks restore the app by themselves', () async {
      final n = ScriptedConnectivity([ProbeResult.noNetwork]);
      net = n;
      container = ProviderContainer(overrides: [
        connectivityServiceProvider.overrideWithValue(n),
        connectivityTimingProvider.overrideWithValue(const ConnectivityTiming(
          whileOnline: Duration(minutes: 1),
          whileOffline: Duration(milliseconds: 20),
          confirmDelay: Duration.zero,
          minRetryFeedback: Duration.zero,
        )),
      ]);
      container.listen(connectivityControllerProvider, (_, _) {});
      addTearDown(container.dispose);
      await pumpEventQueue();
      expect(read().isOffline, isTrue);
      n.set(ProbeResult.ok);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(read().isOnline, isTrue);
    });
  });

  group('ConnectivityGate', () {
    late ScriptedConnectivity net;
    int built = 0;
    int inits = 0;

    Future<ProviderContainer> pump(WidgetTester tester, ScriptedConnectivity n, {Locale? locale}) async {
      net = n;
      built = 0;
      inits = 0;
      late ProviderContainer container;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          connectivityServiceProvider.overrideWithValue(n),
          connectivityTimingProvider.overrideWithValue(ConnectivityTiming.none),
        ],
        child: Consumer(builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => ConnectivityGate(child: child!),
            home: _Probe(onBuild: () => built++, onInit: () => inits++),
          );
        }),
      ));
      await tester.pump();
      await tester.pump();
      return container;
    }

    testWidgets('online: no overlay, the app is shown as is', (tester) async {
      await pump(tester, ScriptedConnectivity());
      expect(find.byKey(const Key('no-internet-screen')), findsNothing);
      expect(find.byKey(const Key('app-body')), findsOneWidget);
    });

    testWidgets('no connection at start-up: a professional "No internet connection" page with Retry, no offline mode', (tester) async {
      await pump(tester, ScriptedConnectivity([ProbeResult.noNetwork]));
      expect(find.byKey(const Key('no-internet-screen')), findsOneWidget);
      expect(find.text('No internet connection'), findsOneWidget);
      expect(find.textContaining('needs an active internet connection'), findsOneWidget);
      expect(find.byKey(const Key('no-internet-retry')), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('Retry while still offline stays on the page; once the connection is back it disappears by itself', (tester) async {
      await pump(tester, ScriptedConnectivity([ProbeResult.noNetwork]));
      await tester.tap(find.byKey(const Key('no-internet-retry')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('no-internet-screen')), findsOneWidget);
      net.set(ProbeResult.ok);
      await tester.tap(find.byKey(const Key('no-internet-retry')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('no-internet-screen')), findsNothing);
    });

    testWidgets('connection lost while using the app: "Connection lost" over the SAME app, which is neither rebuilt from scratch nor re-initialised', (tester) async {
      await pump(tester, ScriptedConnectivity());
      expect(inits, 1);
      net.set(ProbeResult.serverUnreachable);
      net.changes.add(NetworkKind.none);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('Connection lost'), findsOneWidget);
      expect(find.textContaining('session'), findsOneWidget);
      // The app below is still there (same State), only covered.
      expect(find.byKey(const Key('app-body'), skipOffstage: false), findsOneWidget);
      net.set(ProbeResult.ok);
      net.changes.add(NetworkKind.wifi);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('no-internet-screen')), findsNothing);
      expect(inits, 1, reason: 'no screen was re-created: no camera, router or session restart');
    });

    testWidgets('the page is available in Hindi', (tester) async {
      await pump(tester, ScriptedConnectivity([ProbeResult.noNetwork]), locale: const Locale('hi'));
      expect(find.text('इंटरनेट कनेक्शन नहीं है'), findsOneWidget);
    });
  });
}

class _Probe extends StatefulWidget {
  const _Probe({required this.onBuild, required this.onInit});
  final VoidCallback onBuild;
  final VoidCallback onInit;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return const Scaffold(body: Center(child: Text('app', key: Key('app-body'))));
  }
}
