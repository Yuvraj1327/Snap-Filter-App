import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/auth/data/supabase_auth_repository.dart';
import 'package:snap_filter_app/utils/validators.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('mapAuthException', () {
    AuthApiException api(String? code, [String msg = 'x', String status = '400']) =>
        AuthApiException(msg, statusCode: status, code: code);

    test('invalid credentials', () {
      final e = mapAuthException(api('invalid_credentials', 'Invalid login credentials'));
      expect(e.code, 'invalid_credentials');
      expect(e.message, 'Incorrect email or password.');
    });

    test('unverified email', () {
      expect(mapAuthException(api('email_not_confirmed')).code, 'email_not_confirmed');
    });

    test('older servers without an error code are recognised by message', () {
      expect(mapAuthException(api(null, 'Invalid login credentials')).code, 'invalid_credentials');
      expect(mapAuthException(api(null, 'Email not confirmed')).code, 'email_not_confirmed');
      expect(mapAuthException(api(null, 'User already registered')).code, 'user_already_exists');
    });

    test('existing user, weak password, rate limit, signup disabled', () {
      expect(mapAuthException(api('user_already_exists')).code, 'user_already_exists');
      expect(mapAuthException(api('email_exists')).code, 'user_already_exists');
      expect(mapAuthException(api('weak_password')).code, 'weak_password');
      expect(mapAuthException(api('over_email_send_rate_limit', 'x', '429')).code, 'rate_limited');
      expect(mapAuthException(api('signup_disabled')).code, 'signup_disabled');
    });

    test('connectivity failures from the SDK become network errors', () {
      expect(mapAuthException(AuthRetryableFetchException(message: 'offline')).code,
          'network_error');
    });

    test('unknown errors do not leak raw server text', () {
      final e = mapAuthException(api('something_new', 'internal stack trace here'));
      expect(e.code, 'auth_error');
      expect(e.message, isNot(contains('stack trace')));
    });
  });

  group('Validators', () {
    test('email', () {
      expect(Validators.email(''), isNotNull);
      expect(Validators.email('nope'), isNotNull);
      expect(Validators.email('a@b'), isNotNull);
      expect(Validators.email(' a@b.co '), isNull);
    });

    test('new password mirrors the Supabase policy', () {
      expect(Validators.newPassword(''), isNotNull);
      expect(Validators.newPassword('Ab1'), isNotNull);
      expect(Validators.newPassword('alllowercase1'), isNotNull);
      expect(Validators.newPassword('ALLUPPERCASE1'), isNotNull);
      expect(Validators.newPassword('NoDigitsHere'), isNotNull);
      expect(Validators.newPassword('GoodPass1'), isNull);
    });

    test('confirm password', () {
      final v = Validators.confirmPassword(() => 'GoodPass1');
      expect(v('other'), isNotNull);
      expect(v('GoodPass1'), isNull);
    });

    test('full name', () {
      expect(Validators.fullName('  '), isNotNull);
      expect(Validators.fullName('a' * 101), isNotNull);
      expect(Validators.fullName('Asha'), isNull);
    });
  });
}
