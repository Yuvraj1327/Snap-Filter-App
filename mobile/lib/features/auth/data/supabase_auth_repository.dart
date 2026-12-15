import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../../../utils/app_logger.dart';
import 'auth_repository.dart';

/// [AuthRepository] backed by Supabase Auth, the single auth system.
///
/// Sessions are persisted and refreshed by the Supabase SDK (auto-refresh is on
/// by default). The app never stores or handles passwords beyond passing them
/// to Supabase.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._auth, {this.emailRedirectUrl, this.oauthRedirectUrl = defaultOAuthRedirectUrl});

  /// The app's own deep link that Google sign-in returns to. It is registered in the Android
  /// manifest and iOS Info.plist, and must be in Supabase's Auth "Redirect URLs" list.
  static const defaultOAuthRedirectUrl = 'newlooks://login-callback';

  final String oauthRedirectUrl;

  final GoTrueClient _auth;

  /// Optional deep link for the verification email (see `AUTH_REDIRECT_URL`).
  final String? emailRedirectUrl;

  String? get _redirect =>
      (emailRedirectUrl == null || emailRedirectUrl!.isEmpty)
          ? null
          : emailRedirectUrl;

  @override
  bool get hasSession => _auth.currentSession != null;

  @override
  String? get accessToken => _auth.currentSession?.accessToken;

  @override
  Stream<AuthSessionEvent> get events => _auth.onAuthStateChange
      .map((s) => switch (s.event) {
            AuthChangeEvent.signedOut => AuthSessionEvent.signedOut,
            AuthChangeEvent.signedIn ||
            AuthChangeEvent.initialSession ||
            AuthChangeEvent.tokenRefreshed =>
              s.session == null
                  ? AuthSessionEvent.signedOut
                  : AuthSessionEvent.signedIn,
            _ => null,
          })
      .where((e) => e != null)
      .cast<AuthSessionEvent>();

  @override
  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String fullName,
  }) =>
      _guard(() async {
        final res = await _auth.signUp(
          email: email.trim(),
          password: password,
          emailRedirectTo: _redirect,
          // Read by the handle_new_user() trigger to create the profile row.
          data: {'full_name': fullName.trim()},
        );
        return SignUpResult(hasSession: res.session != null);
      });

  @override
  Future<void> signIn({required String email, required String password}) =>
      _guard(() async {
        await _auth.signInWithPassword(email: email.trim(), password: password);
      });

  @override
  Future<void> signInWithGoogle() => _guard(() async {
        final launched = await _auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: oauthRedirectUrl,
          authScreenLaunchMode: LaunchMode.externalApplication,
        );
        if (!launched) throw const AppException.unknown();
      });

  @override
  Future<void> resendVerification(String email) => _guard(() async {
        await _auth.resend(
          type: OtpType.signup,
          email: email.trim(),
          emailRedirectTo: _redirect,
        );
      });

  @override
  Future<void> verifyPassword({required String email, required String password}) =>
      _guard(() async {
        await _auth.signInWithPassword(email: email.trim(), password: password);
      });

  @override
  Future<void> changePassword({required String currentPassword, required String newPassword}) =>
      _guard(() async {
        await _auth.updateUser(
          UserAttributes(password: newPassword, currentPassword: currentPassword),
        );
      });

  @override
  Future<void> changeEmail(String newEmail) => _guard(() async {
        await _auth.updateUser(
          UserAttributes(email: newEmail.trim()),
          emailRedirectTo: _redirect,
        );
      });

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on Object catch (e) {
      // Offline or already-revoked: clear the local session regardless.
      AppLogger.error('Remote sign-out failed; clearing local session', e);
      try {
        await _auth.signOut(scope: SignOutScope.local);
      } on Object catch (e2) {
        AppLogger.error('Local sign-out failed', e2);
      }
    }
  }

  @override
  Future<String?> refresh() async {
    try {
      final res = await _auth.refreshSession();
      return res.session?.accessToken;
    } on Object catch (e) {
      AppLogger.error('Session refresh failed', e);
      return null;
    }
  }

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on AuthException catch (e) {
      throw mapAuthException(e);
    } on TimeoutException {
      throw const AppException.timeout();
    } on Object catch (e) {
      // SocketException / ClientException and friends: no connectivity.
      AppLogger.error('Unexpected auth failure', e);
      throw const AppException.network();
    }
  }
}

/// Converts a Supabase [AuthException] into a user-presentable [AppException].
/// Exposed for unit testing.
AppException mapAuthException(AuthException e) {
  final code = e.code ?? '';
  if (e is AuthRetryableFetchException) return const AppException.network();

  AppException make(String code, String message) =>
      AppException(code: code, message: message, statusCode: _status(e));

  switch (code) {
    case 'invalid_credentials':
      return make('invalid_credentials', 'Incorrect email or password.');
    case 'email_not_confirmed':
      return make('email_not_confirmed',
          'Your email is not verified yet. Check your inbox for the verification link.');
    case 'user_already_exists':
    case 'email_exists':
      return make('user_already_exists',
          'An account with this email already exists. Try logging in.');
    case 'weak_password':
      return make('weak_password',
          'That password is too weak. Use at least 8 characters with upper-case, lower-case and a number.');
    case 'signup_disabled':
      return make('signup_disabled', 'Sign-ups are currently disabled.');
    case 'over_request_rate_limit':
    case 'over_email_send_rate_limit':
      return make('rate_limited',
          'Too many attempts. Please wait a moment and try again.');
    case 'validation_failed':
      return make('invalid_input', 'Please check the details you entered.');
    case 'same_password':
      return make('same_password', 'Choose a password different from your current one.');
    case 'current_password_mismatch':
    case 'current_password_required':
      return make('invalid_credentials', 'Incorrect email or password.');
    case 'reauthentication_needed':
    case 'reauthentication_not_valid':
      return make('reauthentication_needed', 'Please log in again to make this change.');
    case 'email_address_invalid':
      return make('invalid_input', 'Please check the details you entered.');
  }
  // Older/self-hosted GoTrue versions may omit `code`; fall back on the text.
  final msg = e.message.toLowerCase();
  if (msg.contains('invalid login credentials')) {
    return make('invalid_credentials', 'Incorrect email or password.');
  }
  if (msg.contains('email not confirmed')) {
    return make('email_not_confirmed',
        'Your email is not verified yet. Check your inbox for the verification link.');
  }
  if (msg.contains('already registered')) {
    return make('user_already_exists',
        'An account with this email already exists. Try logging in.');
  }
  return make('auth_error', 'Authentication failed. Please try again.');
}

int? _status(AuthException e) => int.tryParse(e.statusCode ?? '');
