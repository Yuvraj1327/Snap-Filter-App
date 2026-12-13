import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';
import 'package:snap_filter_app/features/profile/data/profile_photo_picker.dart';
import 'package:snap_filter_app/features/profile/data/profile_repository.dart';
import 'package:snap_filter_app/features/settings/application/preferences_controller.dart';
import 'package:snap_filter_app/features/settings/application/theme_controller.dart';
import 'package:snap_filter_app/features/settings/data/preferences_repository.dart';
import 'package:snap_filter_app/features/settings/data/theme_store.dart';
import 'package:snap_filter_app/features/auth/application/auth_state.dart';

import '../support/fakes.dart';
import '../support/step7_fakes.dart';

Map<String, dynamic> _body(RequestOptions o) =>
    o.data is Map ? Map<String, dynamic>.from(o.data as Map) : jsonDecode(o.data as String) as Map<String, dynamic>;

void main() {
  group('ProfileRepository', () {
    late ApiHarness api;
    late FakeAdapter storage;
    late ProfileRepository repo;

    setUp(() {
      api = ApiHarness();
      storage = FakeAdapter((_) => jsonResponse(200, <String, dynamic>{}));
      repo = ProfileRepository(api.api, storageHttp: Dio()..httpClientAdapter = storage);
    });

    test('updateDetails sends the name and both optional details (null clears)', () async {
      api.routes({
        'PATCH /users/me/profile': (o) => jsonResponse(200, profileJson(phone: '+91 98765 43210', dateOfBirth: '1995-04-20')),
      });
      final profile = await repo.updateDetails(
        fullName: 'Asha',
        phoneNumber: '+91 98765 43210',
        dateOfBirth: DateTime(1995, 4, 20),
      );
      expect(_body(api.adapter.requests.single), {
        'full_name': 'Asha',
        'phone_number': '+91 98765 43210',
        'date_of_birth': '1995-04-20',
      });
      expect(profile.phoneNumber, '+91 98765 43210');
      expect(profile.dateOfBirth, DateTime(1995, 4, 20));

      await repo.updateDetails(fullName: 'Asha', phoneNumber: null, dateOfBirth: null);
      expect(_body(api.adapter.requests.last), {'full_name': 'Asha', 'phone_number': null, 'date_of_birth': null});
    });

    test('uploadPhoto: signed URL from the API, direct upload without credentials, then confirmation', () async {
      api.routes({
        'POST /users/me/photo/upload-url': (_) => jsonResponse(200, {
              'bucket': 'profile-photos',
              'path': '1111/photo-abc-photo.jpg',
              'upload_url': 'https://storage.test/upload/sign/profile-photos/1111/photo-abc-photo.jpg?token=one-time',
              'token': 'one-time',
            }),
        'PATCH /users/me/photo': (_) => jsonResponse(200, profileJson(photoUrl: 'https://photos.test/me.jpg')),
      });
      final profile = await repo.uploadPhoto(Uint8List.fromList([1, 2, 3]));
      expect(profile.photoUrl, 'https://photos.test/me.jpg');

      expect(api.calls, ['POST /users/me/photo/upload-url', 'PATCH /users/me/photo']);
      expect(_body(api.adapter.requests.last), {'photo_path': '1111/photo-abc-photo.jpg'});

      final put = storage.requests.single;
      expect(put.method, 'PUT');
      expect(put.uri.host, 'storage.test');
      expect(put.uri.queryParameters['token'], 'one-time');
      expect(put.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')),
          reason: 'the app token must never be sent to the storage host');
    });

    test('a failed storage upload is reported and the photo is not confirmed', () async {
      storage.handler = (_) => jsonResponse(400, {'message': 'mime type not supported'});
      api.routes({
        'POST /users/me/photo/upload-url': (_) => jsonResponse(
            200, {'bucket': 'b', 'path': '1111/p.jpg', 'upload_url': 'https://storage.test/u?token=t', 'token': 't'}),
      });
      await expectLater(
        repo.uploadPhoto(Uint8List.fromList([1])),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'upload_failed')),
      );
      expect(api.calls, ['POST /users/me/photo/upload-url'], reason: 'no confirmation after a failed upload');
    });

    test('removePhoto and deleteAccount use the right endpoints and body', () async {
      api.routes({
        'DELETE /users/me/photo': (_) => jsonResponse(200, profileJson()),
        'POST /users/me/account-deletion': (_) => ResponseBody.fromString('', 204),
      });
      expect((await repo.removePhoto()).photoUrl, isNull);
      await repo.deleteAccount(password: 'Secret-1');
      expect(_body(api.adapter.requests.last), {'password': 'Secret-1', 'confirm': true});
    });
  });

  group('PreferencesRepository', () {
    test('fetch parses and update sends only the changed field', () async {
      final api = ApiHarness();
      api.routes({
        'GET /users/me/preferences': (_) => jsonResponse(200, {'theme': 'dark', 'push_enabled': false}),
        'PATCH /users/me/preferences': (_) => jsonResponse(200, {'theme': 'dark', 'push_enabled': true}),
      });
      final repo = PreferencesRepository(api.api);
      final prefs = await repo.fetch();
      expect(prefs.theme, 'dark');
      expect(prefs.pushEnabled, isFalse);

      await repo.update(pushEnabled: true);
      expect(_body(api.adapter.requests.last), {'push_enabled': true});
      await repo.update(theme: 'light');
      expect(_body(api.adapter.requests.last), {'theme': 'light'});
    });
  });

  group('prepareProfilePhoto', () {
    Uint8List png(int w, int h) => Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

    test('crops to a square, resizes and re-encodes as JPEG', () {
      final out = prepareProfilePhoto(png(1200, 600));
      expect(out.take(3), [0xFF, 0xD8, 0xFF]);
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, profilePhotoSize);
      expect(decoded.height, profilePhotoSize);
      expect(out.length, lessThan(2 * 1024 * 1024));
    });

    test('rejects unsupported and unreadable files', () {
      expect(
        () => prepareProfilePhoto(Uint8List.fromList(img.encodeGif(img.Image(width: 4, height: 4)))),
        throwsA(isA<PhotoFailure>().having((f) => f.kind, 'kind', PhotoFailureKind.unsupportedFormat)),
      );
      expect(
        () => prepareProfilePhoto(Uint8List.fromList(List.filled(64, 7))),
        throwsA(isA<PhotoFailure>().having((f) => f.kind, 'kind', PhotoFailureKind.unsupportedFormat)),
      );
      // A JPEG header with no image data behind it.
      expect(
        () => prepareProfilePhoto(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])),
        throwsA(isA<PhotoFailure>().having((f) => f.kind, 'kind', PhotoFailureKind.invalidImage)),
      );
    });
  });

  group('appearance persistence and account sync', () {
    test('the choice is remembered across a restart (new container, same store)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = SharedPreferencesThemeStore(prefs);

      List<Override> overridesFor(ThemeStore s) => [
            themeStoreProvider.overrideWithValue(s),
            authRepositoryProvider.overrideWithValue(FakeAuthRepository()), // signed out
          ];

      final first = ProviderContainer(overrides: overridesFor(store));
      expect(first.read(themeControllerProvider), ThemeMode.light, reason: 'default is light, not the phone setting');
      await first.read(themeControllerProvider.notifier).select(ThemeMode.dark);
      first.dispose();

      final restarted = ProviderContainer(overrides: overridesFor(SharedPreferencesThemeStore(prefs)));
      addTearDown(restarted.dispose);
      expect(restarted.read(themeControllerProvider), ThemeMode.dark);
      expect(prefs.getString('app_theme_mode'), 'dark');
    });

    test('theme names round-trip and unknown values are ignored', () {
      for (final m in ThemeMode.values) {
        expect(themeModeFromName(themeModeName(m)), m);
      }
      expect(themeModeFromName('purple'), isNull);
      expect(themeModeFromName(null), isNull);
    });

    ProviderContainer signedIn(ApiHarness api, ThemeStore store) {
      final profiles = FakeProfileRepository();
      return ProviderContainer(overrides: [
        ...signedInOverrides(api, profiles: profiles),
        themeStoreProvider.overrideWithValue(store),
      ]);
    }

    Future<ProviderContainer> ready(ApiHarness api, ThemeStore store) async {
      final c = signedIn(api, store);
      addTearDown(c.dispose);
      c.read(authControllerProvider); // start restoring the session
      for (var i = 0; i < 20 && c.read(authControllerProvider).status != AuthStatus.authenticated; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(c.read(authControllerProvider).isAuthenticated, isTrue);
      return c;
    }

    test('select saves to the account when signed in, and reports when that fails', () async {
      final api = ApiHarness()
        ..routes({'PATCH /users/me/preferences': (_) => jsonResponse(200, {'theme': 'light', 'push_enabled': true})});
      final c = await ready(api, InMemoryThemeStore());
      expect(await c.read(themeControllerProvider.notifier).select(ThemeMode.light), ThemeChange.saved);
      expect(_body(api.adapter.requests.last), {'theme': 'light'});

      api.routes({'PATCH /users/me/preferences': (_) => jsonResponse(500, errorBody('x', 'no'))});
      expect(await c.read(themeControllerProvider.notifier).select(ThemeMode.dark), ThemeChange.savedLocallyOnly);
      expect(c.read(themeControllerProvider), ThemeMode.dark, reason: 'the device choice still applies');
    });

    test('reconcile: a device with no choice adopts the account theme', () async {
      final api = ApiHarness()
        ..routes({'GET /users/me/preferences': (_) => jsonResponse(200, {'theme': 'dark', 'push_enabled': true})});
      final store = InMemoryThemeStore();
      final c = await ready(api, store);
      await c.read(themeControllerProvider.notifier).reconcileWithAccount();
      expect(c.read(themeControllerProvider), ThemeMode.dark);
      expect(store.read(), isNull, reason: 'adopting the account value is not a local choice');
    });

    test('reconcile: an account default of "system" does not switch a new device away from light', () async {
      final api = ApiHarness()
        ..routes({'GET /users/me/preferences': (_) => jsonResponse(200, {'theme': 'system', 'push_enabled': true})});
      final c = await ready(api, InMemoryThemeStore());
      await c.read(themeControllerProvider.notifier).reconcileWithAccount();
      expect(c.read(themeControllerProvider), ThemeMode.light);
    });

    test('reconcile: a choice made on this device wins and is pushed to the account', () async {
      final api = ApiHarness()
        ..routes({
          'GET /users/me/preferences': (_) => jsonResponse(200, {'theme': 'dark', 'push_enabled': true}),
          'PATCH /users/me/preferences': (_) => jsonResponse(200, {'theme': 'light', 'push_enabled': true}),
        });
      final c = await ready(api, InMemoryThemeStore(ThemeMode.light));
      await c.read(themeControllerProvider.notifier).reconcileWithAccount();
      expect(c.read(themeControllerProvider), ThemeMode.light);
      expect(_body(api.adapter.requests.last), {'theme': 'light'});
    });

    test('reconcile never throws when the account cannot be reached', () async {
      final api = ApiHarness()..routes({'GET /users/me/preferences': (_) => jsonResponse(500, errorBody('x', 'no'))});
      final c = await ready(api, InMemoryThemeStore(ThemeMode.dark));
      await c.read(themeControllerProvider.notifier).reconcileWithAccount();
      expect(c.read(themeControllerProvider), ThemeMode.dark);
    });
  });

  group('push preference controller', () {
    test('applies at once, saves the one field, and rolls back with the error when saving fails', () async {
      final api = ApiHarness()
        ..routes({
          'GET /users/me/preferences': (_) => jsonResponse(200, {'theme': 'system', 'push_enabled': true}),
          'PATCH /users/me/preferences': (_) => jsonResponse(200, {'theme': 'system', 'push_enabled': false}),
        });
      final c = ProviderContainer(overrides: signedInOverrides(api));
      addTearDown(c.dispose);
      await c.read(userPreferencesProvider.future);

      await c.read(userPreferencesProvider.notifier).setPushEnabled(false);
      expect(c.read(userPreferencesProvider).value!.pushEnabled, isFalse);
      expect(_body(api.adapter.requests.last), {'push_enabled': false});

      api.routes({'PATCH /users/me/preferences': (_) => jsonResponse(500, errorBody('server_error', 'Boom'))});
      await expectLater(
          c.read(userPreferencesProvider.notifier).setPushEnabled(true), throwsA(isA<AppException>()));
      expect(c.read(userPreferencesProvider).value!.pushEnabled, isFalse, reason: 'rolled back to the saved value');
    });
  });
}
