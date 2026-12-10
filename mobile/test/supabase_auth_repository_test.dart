import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/auth/data/auth_repository.dart';
import 'package:snap_filter_app/features/auth/data/supabase_auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Drives the real Supabase Auth client (gotrue) against canned HTTP responses
/// shaped like Supabase Auth's REST API, so the SDK's parsing and our error
/// mapping are exercised without a live project.
void main() {
  late List<http.Request> requests;
  late http.Response Function(http.Request) respond;

  Map<String, dynamic> user() => {
        'id': '11111111-1111-1111-1111-111111111111',
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': 'asha@example.com',
        'app_metadata': <String, dynamic>{},
        'user_metadata': {'full_name': 'Asha Rao'},
        'created_at': '2026-12-01T10:00:00Z',
      };

  Map<String, dynamic> session(String access) => {
        'access_token': access,
        'refresh_token': 'refresh-$access',
        'expires_in': 3600,
        'token_type': 'bearer',
        'user': user(),
      };

  http.Response json(int status, Object body) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  SupabaseAuthRepository build({String? redirect}) {
    final client = MockClient((req) async {
      requests.add(req);
      return respond(req);
    });
    final auth = GoTrueClient(
      url: 'https://project.supabase.test/auth/v1',
      headers: {'apikey': 'anon-key'},
      httpClient: client,
      autoRefreshToken: false,
      flowType: AuthFlowType.implicit,
    );
    return SupabaseAuthRepository(auth, emailRedirectUrl: redirect);
  }

  setUp(() {
    requests = [];
    respond = (_) => json(500, {});
  });

  test('sign-in stores the session and exposes the access token', () async {
    respond = (_) => json(200, session('access-1'));
    final repo = build();
    expect(repo.hasSession, isFalse);
    await repo.signIn(email: ' asha@example.com ', password: 'GoodPass1');
    expect(repo.hasSession, isTrue);
    expect(repo.accessToken, 'access-1');
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['email'], 'asha@example.com'); // trimmed
    expect(requests.single.url.path, '/auth/v1/token');
  });

  test('invalid credentials from Supabase map to a friendly error', () async {
    respond = (_) => json(400, {
          'code': 400,
          'error_code': 'invalid_credentials',
          'msg': 'Invalid login credentials',
        });
    final repo = build();
    await expectLater(
      repo.signIn(email: 'a@b.co', password: 'x'),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'invalid_credentials')),
    );
    expect(repo.hasSession, isFalse);
  });

  test('unverified email on login maps to email_not_confirmed', () async {
    respond = (_) => json(400, {
          'code': 400,
          'error_code': 'email_not_confirmed',
          'msg': 'Email not confirmed',
        });
    await expectLater(
      build().signIn(email: 'a@b.co', password: 'GoodPass1'),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'email_not_confirmed')),
    );
  });

  test('sign-up with email confirmation enabled returns no session', () async {
    respond = (_) => json(200, user());
    final repo = build(redirect: 'myapp://login-callback');
    final result = await repo.signUp(
        email: 'asha@example.com', password: 'GoodPass1', fullName: '  Asha Rao ');
    expect(result.hasSession, isFalse);
    expect(repo.hasSession, isFalse);

    final req = requests.single;
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    // full_name goes in user metadata, where the profile trigger reads it.
    expect((body['data'] as Map)['full_name'], 'Asha Rao');
    expect(req.url.queryParameters['redirect_to'], 'myapp://login-callback');
    expect(req.body, isNot(contains('role'))); // never sends a role
  });

  test('sign-up with confirmation disabled returns a session', () async {
    respond = (_) => json(200, session('access-new'));
    final repo = build();
    final result = await repo.signUp(
        email: 'asha@example.com', password: 'GoodPass1', fullName: 'Asha');
    expect(result.hasSession, isTrue);
    expect(repo.accessToken, 'access-new');
  });

  test('weak password and rate limits map to friendly errors', () async {
    respond = (_) => json(422, {
          'code': 422,
          'error_code': 'weak_password',
          'msg': 'Password should contain at least one character of each',
        });
    await expectLater(
      build().signUp(email: 'a@b.co', password: 'weakweak', fullName: 'A'),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'weak_password')),
    );

    respond = (_) => json(429, {
          'code': 429,
          'error_code': 'over_email_send_rate_limit',
          'msg': 'email rate limit exceeded',
        });
    await expectLater(
      build().resendVerification('a@b.co'),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'rate_limited')),
    );
  });

  test('resend verification calls the resend endpoint for a signup', () async {
    respond = (_) => json(200, <String, dynamic>{});
    await build().resendVerification(' asha@example.com ');
    final req = requests.single;
    expect(req.url.path, '/auth/v1/resend');
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    expect(body['type'], 'signup');
    expect(body['email'], 'asha@example.com');
  });

  test('refresh swaps in a new access token', () async {
    var n = 0;
    respond = (req) => req.url.queryParameters['grant_type'] == 'refresh_token'
        ? json(200, session('access-refreshed'))
        : json(200, session('access-${++n}'));
    final repo = build();
    await repo.signIn(email: 'a@b.co', password: 'GoodPass1');
    expect(repo.accessToken, 'access-1');
    expect(await repo.refresh(), 'access-refreshed');
    expect(repo.accessToken, 'access-refreshed');
  });

  test('a revoked refresh token yields null (so the app signs out)', () async {
    respond = (req) => req.url.queryParameters['grant_type'] == 'refresh_token'
        ? json(400, {'code': 400, 'error_code': 'refresh_token_not_found', 'msg': 'Invalid Refresh Token'})
        : json(200, session('access-1'));
    final repo = build();
    await repo.signIn(email: 'a@b.co', password: 'GoodPass1');
    expect(await repo.refresh(), isNull);
  });

  test('sign-out clears the session and emits signedOut', () async {
    respond = (req) =>
        req.url.path.endsWith('/logout') ? http.Response('', 204) : json(200, session('access-1'));
    final repo = build();
    await repo.signIn(email: 'a@b.co', password: 'GoodPass1');
    final events = <AuthSessionEvent>[];
    final sub = repo.events.listen(events.add);
    await repo.signOut();
    await Future<void>.delayed(Duration.zero);
    expect(repo.hasSession, isFalse);
    expect(repo.accessToken, isNull);
    expect(events, contains(AuthSessionEvent.signedOut));
    await sub.cancel();
  });

  test('sign-out still clears the local session when the server is unreachable', () async {
    var offline = false;
    respond = (req) {
      if (offline) throw http.ClientException('offline');
      return json(200, session('access-1'));
    };
    final repo = build();
    await repo.signIn(email: 'a@b.co', password: 'GoodPass1');
    offline = true;
    await repo.signOut();
    expect(repo.hasSession, isFalse);
  });

  test('connectivity failures during sign-in map to a network error', () async {
    respond = (_) => throw http.ClientException('Connection refused');
    await expectLater(
      build().signIn(email: 'a@b.co', password: 'GoodPass1'),
      throwsA(isA<AppException>().having((e) => e.isNetworkProblem, 'network', isTrue)),
    );
  });
}
