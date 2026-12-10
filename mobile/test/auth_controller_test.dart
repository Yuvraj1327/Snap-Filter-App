import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/auth/application/auth_controller.dart';
import 'package:snap_filter_app/features/auth/application/auth_state.dart';
import 'package:snap_filter_app/features/auth/data/auth_repository.dart';
import 'package:snap_filter_app/routing/app_router.dart';
import 'package:snap_filter_app/routing/app_routes.dart';

import 'support/fakes.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeProfileRepository profiles;
  late ProviderContainer container;

  ProviderContainer build() {
    final c = ProviderContainer(overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      authRepositoryProvider.overrideWithValue(auth),
      profileRepositoryProvider.overrideWithValue(profiles),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  AuthState read() => container.read(authControllerProvider);
  AuthController ctl() => container.read(authControllerProvider.notifier);

  /// Starts the controller and waits for the first restore to finish.
  Future<void> start() async {
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() {
    auth = FakeAuthRepository();
    profiles = FakeProfileRepository();
  });

  group('session restore', () {
    test('no stored session -> unauthenticated', () async {
      container = build();
      await start();
      expect(read().status, AuthStatus.unauthenticated);
      expect(profiles.fetchCount, 0);
    });

    test('stored session is verified against FastAPI and persists', () async {
      auth.hasSession = true;
      container = build();
      await start();
      expect(read().status, AuthStatus.authenticated);
      expect(read().profile?.fullName, 'Asha Rao');
      expect(profiles.fetchCount, 1);
    });

    test('stored session rejected by the API (401) -> signed out with notice', () async {
      auth.hasSession = true;
      profiles.fetchError = const AppException(
          code: 'token_expired', message: 'Expired', statusCode: 401);
      container = build();
      await start();
      expect(read().status, AuthStatus.unauthenticated);
      expect(read().notice?.code, 'session_expired');
      expect(auth.calls, contains('signOut'));
    });

    test('disabled account (403) -> signed out with the server message', () async {
      auth.hasSession = true;
      profiles.fetchError = const AppException(
          code: 'account_disabled', message: 'This account has been disabled.', statusCode: 403);
      container = build();
      await start();
      expect(read().status, AuthStatus.unauthenticated);
      expect(read().notice?.message, 'This account has been disabled.');
    });

    test('API unreachable -> bootstrapFailed (retry/logout), session kept', () async {
      auth.hasSession = true;
      profiles.fetchError = const AppException.network();
      container = build();
      await start();
      expect(read().status, AuthStatus.bootstrapFailed);
      expect(auth.calls, isNot(contains('signOut')));

      profiles.fetchError = null;
      await ctl().retryBootstrap();
      expect(read().status, AuthStatus.authenticated);
    });

    test('server error (5xx) is treated as a retryable failure, not a logout', () async {
      auth.hasSession = true;
      profiles.fetchError = const AppException.unknown(503);
      container = build();
      await start();
      expect(read().status, AuthStatus.bootstrapFailed);
    });
  });

  group('login', () {
    test('success: Supabase sign-in then profile from FastAPI', () async {
      container = build();
      await start();
      await ctl().signIn(email: 'asha@example.com', password: 'GoodPass1');
      expect(read().status, AuthStatus.authenticated);
      expect(read().profile?.email, 'asha@example.com');
      expect(auth.calls, contains('signIn:asha@example.com'));
    });

    test('invalid credentials: error surfaces, nothing fetched', () async {
      auth.signInError = const AppException(
          code: 'invalid_credentials', message: 'Incorrect email or password.');
      container = build();
      await start();
      await expectLater(
        ctl().signIn(email: 'a@b.co', password: 'x'),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'invalid_credentials')),
      );
      expect(read().status, AuthStatus.unauthenticated);
      expect(profiles.fetchCount, 0);
    });

    test('backend rejects a fresh login (disabled) -> signed out and error thrown', () async {
      profiles.fetchError = const AppException(
          code: 'account_disabled', message: 'Disabled', statusCode: 403);
      container = build();
      await start();
      await expectLater(
        ctl().signIn(email: 'a@b.co', password: 'GoodPass1'),
        throwsA(isA<AppException>()),
      );
      expect(read().status, AuthStatus.unauthenticated);
      expect(read().notice, isNull);
      expect(auth.hasSession, isFalse);
    });

    test('unverified email error is passed through', () async {
      auth.signInError = const AppException(
          code: 'email_not_confirmed', message: 'Verify first');
      container = build();
      await start();
      await expectLater(
        ctl().signIn(email: 'a@b.co', password: 'GoodPass1'),
        throwsA(isA<AppException>().having((e) => e.code, 'code', 'email_not_confirmed')),
      );
    });
  });

  group('sign up', () {
    test('email verification required -> no session, stays signed out', () async {
      container = build();
      await start();
      final outcome = await ctl()
          .signUp(email: 'new@example.com', password: 'GoodPass1', fullName: 'New User');
      expect(outcome, SignUpOutcome.emailVerificationRequired);
      expect(read().status, AuthStatus.unauthenticated);
      expect(auth.calls, contains('signUp:new@example.com:New User'));
      expect(profiles.fetchCount, 0);
    });

    test('verification disabled -> signed in and profile loaded', () async {
      auth.signUpReturnsSession = true;
      container = build();
      await start();
      final outcome = await ctl()
          .signUp(email: 'new@example.com', password: 'GoodPass1', fullName: 'New User');
      expect(outcome, SignUpOutcome.signedIn);
      expect(read().status, AuthStatus.authenticated);
    });

    test('existing email error surfaces', () async {
      auth.signUpError = const AppException(
          code: 'user_already_exists', message: 'Exists');
      container = build();
      await start();
      await expectLater(
        ctl().signUp(email: 'a@b.co', password: 'GoodPass1', fullName: 'A'),
        throwsA(isA<AppException>()),
      );
    });

    test('resend verification delegates to Supabase', () async {
      container = build();
      await start();
      await ctl().resendVerification('new@example.com');
      expect(auth.calls, contains('resend:new@example.com'));
    });
  });

  group('logout and session loss', () {
    test('logout ends the session and clears profile data', () async {
      auth.hasSession = true;
      container = build();
      await start();
      await ctl().signOut();
      expect(read().status, AuthStatus.unauthenticated);
      expect(read().profile, isNull);
      expect(read().notice, isNull);
      expect(auth.hasSession, isFalse);
    });

    test('Supabase signedOut event (refresh token expired) -> login with notice', () async {
      auth.hasSession = true;
      container = build();
      await start();
      auth.emit(AuthSessionEvent.signedOut);
      await Future<void>.delayed(Duration.zero);
      expect(read().status, AuthStatus.unauthenticated);
      expect(read().notice?.code, 'session_expired');
      expect(read().profile, isNull);
    });

    test('a user-initiated logout does not produce an expiry notice', () async {
      auth.hasSession = true;
      container = build();
      await start();
      await ctl().signOut();
      auth.emit(AuthSessionEvent.signedOut);
      await Future<void>.delayed(Duration.zero);
      expect(read().notice, isNull);
    });

    test('API client reporting an expired session signs the user out', () async {
      auth.hasSession = true;
      container = build();
      await start();
      ctl().handleSessionExpired();
      await Future<void>.delayed(Duration.zero);
      expect(read().status, AuthStatus.unauthenticated);
      expect(read().notice?.code, 'session_expired');
    });
  });

  group('profile', () {
    test('update sends only the changed field and updates state', () async {
      auth.hasSession = true;
      container = build();
      await start();
      await ctl().updateProfile(fullName: 'Asha K Rao');
      expect(profiles.updates.single, {'full_name': 'Asha K Rao', 'language_code': null});
      expect(read().profile?.fullName, 'Asha K Rao');
    });

    test('failed update keeps the previous profile and rethrows', () async {
      auth.hasSession = true;
      container = build();
      await start();
      profiles.updateError = const AppException(
          code: 'validation_error', message: 'Bad', statusCode: 422);
      await expectLater(ctl().updateProfile(fullName: 'x'), throwsA(isA<AppException>()));
      expect(read().profile?.fullName, 'Asha Rao');
    });
  });

  group('route protection', () {
    test('unauthenticated users are sent to login from protected pages', () {
      for (final p in [AppRoutes.home, AppRoutes.profile, AppRoutes.settings, '/info/help', AppRoutes.splash]) {
        expect(authRedirect(AuthStatus.unauthenticated, p), AppRoutes.login, reason: p);
      }
    });

    test('unauthenticated users can reach login, sign-up and verify-email', () {
      for (final p in [AppRoutes.login, AppRoutes.signUp, AppRoutes.verifyEmail]) {
        expect(authRedirect(AuthStatus.unauthenticated, p), isNull, reason: p);
      }
    });

    test('authenticated users bounce off the auth screens to home', () {
      for (final p in [AppRoutes.login, AppRoutes.signUp, AppRoutes.verifyEmail, AppRoutes.splash]) {
        expect(authRedirect(AuthStatus.authenticated, p), AppRoutes.home, reason: p);
      }
      expect(authRedirect(AuthStatus.authenticated, AppRoutes.profile), isNull);
    });

    test('while initializing or when the API is unreachable everything goes to splash', () {
      for (final s in [AuthStatus.initializing, AuthStatus.bootstrapFailed]) {
        expect(authRedirect(s, AppRoutes.home), AppRoutes.splash);
        expect(authRedirect(s, AppRoutes.splash), isNull);
      }
    });
  });
}
