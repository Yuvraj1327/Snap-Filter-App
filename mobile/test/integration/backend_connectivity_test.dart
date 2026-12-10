/// Exercises the real [ApiClient] against a running FastAPI instance.
///
/// Skipped unless the API details are supplied; use
/// `python test/integration/run_against_local_backend.py` which starts a
/// throwaway database + the real backend and passes everything in.
@TestOn('vm')
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/network/access_token_provider.dart';
import 'package:snap_filter_app/core/network/api_client.dart';
import 'package:snap_filter_app/features/profile/data/profile_repository.dart';

const _baseUrl = String.fromEnvironment('E2E_API_BASE_URL');
const _token = String.fromEnvironment('E2E_TOKEN');
const _expiredToken = String.fromEnvironment('E2E_EXPIRED_TOKEN');
const _disabledToken = String.fromEnvironment('E2E_DISABLED_TOKEN');
const _unknownUserToken = String.fromEnvironment('E2E_NO_PROFILE_TOKEN');

class _Tokens implements AccessTokenProvider {
  _Tokens(this.accessToken, {this.refreshTo});

  @override
  String? accessToken;
  final String? refreshTo;
  int refreshes = 0;

  @override
  Future<String?> refresh() async {
    refreshes++;
    accessToken = refreshTo;
    return refreshTo;
  }
}

AppConfig _config(String url) => AppConfig(
      environment: AppEnvironment.dev,
      apiBaseUrl: url,
      supabaseUrl: '',
      supabaseAnonKey: '',
      supportEmail: '',
      websiteUrl: '',
      instagramUrl: '',
    );

void main() {
  final skip = _baseUrl.isEmpty ? 'E2E_API_BASE_URL not set' : null;

  late int expired;
  ApiClient client(_Tokens t, {String? url}) => ApiClient(
        config: _config(url ?? _baseUrl),
        tokens: t,
        onSessionExpired: () => expired++,
        dio: Dio(),
      );

  setUp(() => expired = 0);

  test('valid token: profile is fetched from the real backend', () async {
    final repo = ProfileRepository(client(_Tokens(_token)));
    final profile = await repo.fetchProfile();
    expect(profile.email, 'e2e@example.test');
    expect(profile.fullName, 'E2E User');
    expect(profile.referralCode, isNotEmpty);
    expect(expired, 0);
  }, skip: skip);

  test('profile update is persisted by the backend', () async {
    final repo = ProfileRepository(client(_Tokens(_token)));
    final updated = await repo.updateProfile(fullName: 'Renamed E2E');
    expect(updated.fullName, 'Renamed E2E');
    expect((await repo.fetchProfile()).fullName, 'Renamed E2E');
  }, skip: skip);

  test('users cannot change their own role: the backend rejects it with 422', () async {
    final api = client(_Tokens(_token));
    await expectLater(
      api.patchJson('/users/me/profile', body: {'role': 'admin'}),
      throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 422)),
    );
    final me = await api.getJson('/users/me');
    expect(me['role'], 'customer');
  }, skip: skip);

  test('no token: unauthorized request is rejected with 401 and expiry signalled', () async {
    final api = client(_Tokens(null));
    await expectLater(
      api.getJson('/users/me/profile'),
      throwsA(isA<AppException>()
          .having((e) => e.statusCode, 'status', 401)
          .having((e) => e.code, 'code', 'missing_token')),
    );
    expect(expired, 1);
  }, skip: skip);

  test('garbage token is rejected with 401', () async {
    final api = client(_Tokens('not-a-jwt'));
    await expectLater(api.getJson('/users/me/profile'),
        throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 401)));
  }, skip: skip);

  test('expired token is refreshed once and the request succeeds', () async {
    final tokens = _Tokens(_expiredToken, refreshTo: _token);
    final profile = await ProfileRepository(client(tokens)).fetchProfile();
    expect(profile.email, 'e2e@example.test');
    expect(tokens.refreshes, 1);
    expect(expired, 0);
  }, skip: skip);

  test('expired token that cannot be refreshed signals session expiry', () async {
    final tokens = _Tokens(_expiredToken);
    await expectLater(
      client(tokens).getJson('/users/me/profile'),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'token_expired')),
    );
    expect(expired, 1);
  }, skip: skip);

  test('disabled account is refused with 403 account_disabled', () async {
    await expectLater(
      client(_Tokens(_disabledToken)).getJson('/users/me/profile'),
      throwsA(isA<AppException>()
          .having((e) => e.statusCode, 'status', 403)
          .having((e) => e.code, 'code', 'account_disabled')),
    );
  }, skip: skip);

  test('valid token for a user with no profile is refused with 403', () async {
    await expectLater(
      client(_Tokens(_unknownUserToken)).getJson('/users/me/profile'),
      throwsA(isA<AppException>()
          .having((e) => e.statusCode, 'status', 403)
          .having((e) => e.code, 'code', 'profile_not_found')),
    );
  }, skip: skip);

  test('unreachable server maps to a network error', () async {
    await expectLater(
      client(_Tokens(_token), url: 'http://127.0.0.1:1').getJson('/users/me'),
      throwsA(isA<AppException>().having((e) => e.isNetworkProblem, 'network', isTrue)),
    );
  }, skip: skip);
}
