import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/network/api_client.dart';

import 'support/fakes.dart';

void main() {
  late FakeAuthRepository tokens;
  late FakeAdapter adapter;
  late int expiredCalls;

  ApiClient build() {
    final dio = Dio()..httpClientAdapter = adapter;
    return ApiClient(
      config: testConfig,
      tokens: tokens,
      onSessionExpired: () => expiredCalls++,
      dio: dio,
    );
  }

  setUp(() {
    tokens = FakeAuthRepository(hasSession: true);
    adapter = FakeAdapter((_) => jsonResponse(200, {'ok': true}));
    expiredCalls = 0;
  });

  test('prefixes /api/v1 and attaches the bearer token', () async {
    final body = await build().getJson('/users/me/profile');
    expect(body, {'ok': true});
    final req = adapter.requests.single;
    expect(req.uri.toString(), 'http://api.test/api/v1/users/me/profile');
    expect(req.headers['Authorization'], 'Bearer token-1');
  });

  test('sends no Authorization header when signed out', () async {
    tokens.hasSession = false;
    await build().getJson('/health');
    expect(adapter.requests.single.headers.containsKey('Authorization'), isFalse);
  });

  test('PATCH sends the JSON body', () async {
    await build().patchJson('/users/me/profile', body: {'full_name': 'New'});
    final req = adapter.requests.single;
    expect(req.method, 'PATCH');
    expect(req.data, {'full_name': 'New'});
  });

  test('on 401 refreshes the session once and retries with the new token', () async {
    adapter.handler = (o) => o.headers['Authorization'] == 'Bearer token-2'
        ? jsonResponse(200, {'ok': true})
        : jsonResponse(401, errorBody('token_expired', 'Expired'));
    final body = await build().getJson('/users/me');
    expect(body, {'ok': true});
    expect(tokens.calls.where((c) => c == 'refresh'), hasLength(1));
    expect(adapter.requests, hasLength(2));
    expect(expiredCalls, 0);
  });

  test('a 401 that survives the refresh signals session expiry', () async {
    adapter.handler = (_) => jsonResponse(401, errorBody('invalid_token', 'Bad'));
    await expectLater(
      build().getJson('/users/me'),
      throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 401)),
    );
    expect(expiredCalls, 1);
    expect(adapter.requests, hasLength(2));
  });

  test('a 401 with an unrefreshable session signals expiry without retrying', () async {
    tokens.refreshedToken = null;
    adapter.handler = (_) => jsonResponse(401, errorBody('token_expired', 'Expired'));
    await expectLater(build().getJson('/users/me'), throwsA(isA<AppException>()));
    expect(expiredCalls, 1);
    expect(adapter.requests, hasLength(1));
  });

  test('parses the backend error envelope (403 account_disabled)', () async {
    adapter.handler = (_) => jsonResponse(403, errorBody('account_disabled', 'Disabled'));
    await expectLater(
      build().getJson('/users/me'),
      throwsA(isA<AppException>()
          .having((e) => e.code, 'code', 'account_disabled')
          .having((e) => e.statusCode, 'status', 403)),
    );
    expect(expiredCalls, 0);
  });

  test('validation errors surface the envelope (422)', () async {
    adapter.handler = (_) => jsonResponse(422, errorBody('validation_error', 'Invalid'));
    await expectLater(
      build().patchJson('/users/me/profile', body: {'role': 'admin'}),
      throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 422)),
    );
  });

  test('non-envelope responses become unknown_error', () async {
    adapter.handler = (_) => ResponseBody.fromString('<html>bad gateway</html>', 502);
    await expectLater(
      build().getJson('/users/me'),
      throwsA(isA<AppException>()
          .having((e) => e.code, 'code', 'unknown_error')
          .having((e) => e.statusCode, 'status', 502)),
    );
  });

  test('timeouts map to a timeout error', () async {
    adapter.handler = (o) => throw DioException.receiveTimeout(
        timeout: const Duration(seconds: 1), requestOptions: o);
    await expectLater(
      build().getJson('/users/me'),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'timeout')),
    );
  });

  test('connection failures map to a network error', () async {
    adapter.handler = (o) => throw DioException.connectionError(
        requestOptions: o, reason: 'refused');
    await expectLater(
      build().getJson('/users/me'),
      throwsA(isA<AppException>()
          .having((e) => e.code, 'code', 'network_error')
          .having((e) => e.isNetworkProblem, 'isNetworkProblem', isTrue)),
    );
  });

  group('write methods', () {
    test('POST and PUT send JSON bodies with the bearer token', () async {
      final api = build();
      await api.postJson('/referrals/apply', body: {'code': 'ABC'});
      await api.putJson('/devices/1', body: {'push_token': 't'});
      expect(adapter.requests[0].method, 'POST');
      expect(adapter.requests[0].data, {'code': 'ABC'});
      expect(adapter.requests[0].headers['Authorization'], 'Bearer token-1');
      expect(adapter.requests[1].method, 'PUT');
      expect(adapter.requests[1].uri.path, '/api/v1/devices/1');
    });

    test('204 responses are accepted for DELETE and empty POST', () async {
      adapter.handler = (_) => ResponseBody.fromString('', 204);
      final api = build();
      await api.deleteEmpty('/devices/1');
      await api.postEmpty('/notifications/1/read');
      expect(adapter.requests.map((r) => r.method), ['DELETE', 'POST']);
    });

    test('an empty body is still an error where JSON is expected', () async {
      adapter.handler = (_) => ResponseBody.fromString('', 204);
      await expectLater(build().postJson('/x', body: {}), throwsA(isA<AppException>()));
    });

    test('errors from write calls carry the backend code', () async {
      adapter.handler = (_) => jsonResponse(409, errorBody('referral_already_applied', 'Already.'));
      await expectLater(
        build().postJson('/referrals/apply', body: {'code': 'A'}),
        throwsA(isA<AppException>()
            .having((e) => e.code, 'code', 'referral_already_applied')
            .having((e) => e.statusCode, 'status', 409)),
      );
    });
  });
}
