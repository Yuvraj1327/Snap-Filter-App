/// Exercises the real [ApiClient] against a running FastAPI instance.
///
/// Skipped unless the API details are supplied; use
/// `python test/integration/run_against_local_backend.py` which starts a
/// throwaway database + the real backend and passes everything in.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/network/access_token_provider.dart';
import 'package:snap_filter_app/core/network/api_client.dart';
import 'package:snap_filter_app/features/profile/data/profile_repository.dart';
import 'package:snap_filter_app/features/settings/data/preferences_repository.dart';

const _baseUrl = String.fromEnvironment('E2E_API_BASE_URL');
const _token = String.fromEnvironment('E2E_TOKEN');
const _expiredToken = String.fromEnvironment('E2E_EXPIRED_TOKEN');
const _disabledToken = String.fromEnvironment('E2E_DISABLED_TOKEN');
const _unknownUserToken = String.fromEnvironment('E2E_NO_PROFILE_TOKEN');
const _adminToken = String.fromEnvironment('E2E_ADMIN_TOKEN');
const _deleteToken = String.fromEnvironment('E2E_DELETE_TOKEN');
const _accountPassword = String.fromEnvironment('E2E_ACCOUNT_PASSWORD');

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

  test(
    'users cannot change their own role: the backend rejects it with 422',
    () async {
      final api = client(_Tokens(_token));
      await expectLater(
        api.patchJson('/users/me/profile', body: {'role': 'admin'}),
        throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 422)),
      );
      final me = await api.getJson('/users/me');
      expect(me['role'], 'customer');
    },
    skip: skip,
  );

  test(
    'no token: unauthorized request is rejected with 401 and expiry signalled',
    () async {
      final api = client(_Tokens(null));
      await expectLater(
        api.getJson('/users/me/profile'),
        throwsA(
          isA<AppException>()
              .having((e) => e.statusCode, 'status', 401)
              .having((e) => e.code, 'code', 'missing_token'),
        ),
      );
      expect(expired, 1);
    },
    skip: skip,
  );

  test('garbage token is rejected with 401', () async {
    final api = client(_Tokens('not-a-jwt'));
    await expectLater(
      api.getJson('/users/me/profile'),
      throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 401)),
    );
  }, skip: skip);

  test('expired token is refreshed once and the request succeeds', () async {
    final tokens = _Tokens(_expiredToken, refreshTo: _token);
    final profile = await ProfileRepository(client(tokens)).fetchProfile();
    expect(profile.email, 'e2e@example.test');
    expect(tokens.refreshes, 1);
    expect(expired, 0);
  }, skip: skip);

  test(
    'expired token that cannot be refreshed signals session expiry',
    () async {
      final tokens = _Tokens(_expiredToken);
      await expectLater(
        client(tokens).getJson('/users/me/profile'),
        throwsA(
          isA<AppException>().having((e) => e.code, 'code', 'token_expired'),
        ),
      );
      expect(expired, 1);
    },
    skip: skip,
  );

  test('disabled account is refused with 403 account_disabled', () async {
    await expectLater(
      client(_Tokens(_disabledToken)).getJson('/users/me/profile'),
      throwsA(
        isA<AppException>()
            .having((e) => e.statusCode, 'status', 403)
            .having((e) => e.code, 'code', 'account_disabled'),
      ),
    );
  }, skip: skip);

  test('valid token for a user with no profile is refused with 403', () async {
    await expectLater(
      client(_Tokens(_unknownUserToken)).getJson('/users/me/profile'),
      throwsA(
        isA<AppException>()
            .having((e) => e.statusCode, 'status', 403)
            .having((e) => e.code, 'code', 'profile_not_found'),
      ),
    );
  }, skip: skip);

  test('unreachable server maps to a network error', () async {
    await expectLater(
      client(_Tokens(_token), url: 'http://127.0.0.1:1').getJson('/users/me'),
      throwsA(
        isA<AppException>().having(
          (e) => e.isNetworkProblem,
          'network',
          isTrue,
        ),
      ),
    );
  }, skip: skip);

  group('customer settings', () {
    test('personal details are saved, returned and can be cleared', () async {
      final repo = ProfileRepository(client(_Tokens(_token)));
      final saved = await repo.updateDetails(
        fullName: 'Settings User',
        phoneNumber: '+91 98765 43210',
        dateOfBirth: DateTime(1995, 4, 9),
      );
      expect(saved.fullName, 'Settings User');
      expect(saved.phoneNumber, '+91 98765 43210');
      expect(saved.dateOfBirth, DateTime(1995, 4, 9));
      final reloaded = await repo.fetchProfile();
      expect(reloaded.phoneNumber, '+91 98765 43210');
      expect(reloaded.dateOfBirth, DateTime(1995, 4, 9));

      final cleared = await repo.updateDetails(
        fullName: 'Settings User',
        phoneNumber: null,
        dateOfBirth: null,
      );
      expect(cleared.phoneNumber, isNull);
      expect(cleared.dateOfBirth, isNull);
    }, skip: skip);

    test(
      'an invalid phone number is rejected with 422 and nothing is saved',
      () async {
        final repo = ProfileRepository(client(_Tokens(_token)));
        await expectLater(
          repo.updateDetails(
            fullName: 'Nope',
            phoneNumber: '12',
            dateOfBirth: null,
          ),
          throwsA(
            isA<AppException>().having((e) => e.statusCode, 'status', 422),
          ),
        );
        expect((await repo.fetchProfile()).fullName, isNot('Nope'));
      },
      skip: skip,
    );

    test(
      'preferences default to system theme + push on, and persist changes',
      () async {
        final repo = PreferencesRepository(client(_Tokens(_token)));
        final initial = await repo.fetch();
        expect(initial.theme, 'system');
        expect(initial.pushEnabled, isTrue);

        await repo.update(theme: 'dark');
        await repo.update(pushEnabled: false);
        final stored = await PreferencesRepository(
          client(_Tokens(_token)),
        ).fetch();
        expect(stored.theme, 'dark');
        expect(stored.pushEnabled, isFalse);

        await expectLater(
          client(
            _Tokens(_token),
          ).patchJson('/users/me/preferences', body: {'theme': 'neon'}),
          throwsA(
            isA<AppException>().having((e) => e.statusCode, 'status', 422),
          ),
        );
        expect((await repo.fetch()).theme, 'dark');
      },
      skip: skip,
    );

    test('profile photo: signed upload, confirm, then remove', () async {
      final repo = ProfileRepository(client(_Tokens(_token)));
      final jpeg = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 16, height: 16)),
      );

      final withPhoto = await repo.uploadPhoto(jpeg);
      expect(withPhoto.photoUrl, isNotNull);
      expect(withPhoto.photoUrl, contains('/storage/v1/'));
      expect((await repo.fetchProfile()).photoUrl, isNotNull);

      final without = await repo.removePhoto();
      expect(without.photoUrl, isNull);
      expect((await repo.fetchProfile()).photoUrl, isNull);
    }, skip: skip);

    test('a photo path that was never uploaded is refused', () async {
      await expectLater(
        client(
          _Tokens(_token),
        ).patchJson('/users/me/photo', body: {'photo_path': 'not-my-id/x.jpg'}),
        throwsA(
          isA<AppException>().having(
            (e) => e.statusCode,
            'status',
            anyOf(400, 403, 404, 422),
          ),
        ),
      );
    }, skip: skip);

    test(
      'admin accounts cannot delete themselves through the customer endpoint',
      () async {
        await expectLater(
          ProfileRepository(
            client(_Tokens(_adminToken)),
          ).deleteAccount(password: _accountPassword),
          throwsA(
            isA<AppException>().having(
              (e) => e.statusCode,
              'status',
              anyOf(403, 409),
            ),
          ),
        );
      },
      skip: skip,
    );

    test(
      'account deletion: wrong password keeps the account, correct one erases it',
      () async {
        final repo = ProfileRepository(client(_Tokens(_deleteToken)));
        await expectLater(
          repo.deleteAccount(password: 'Wrong-Password-9'),
          throwsA(
            isA<AppException>().having((e) => e.statusCode, 'status', 403),
          ),
        );
        expect(
          expired,
          0,
          reason: 'a wrong password must not look like an expired session',
        );
        expect((await repo.fetchProfile()).fullName, 'Delete Me');

        await repo.deleteAccount(password: _accountPassword);

        await expectLater(
          repo.fetchProfile(),
          throwsA(
            isA<AppException>().having((e) => e.statusCode, 'status', 403),
          ),
        );
      },
      skip: skip,
    );
  });
}
