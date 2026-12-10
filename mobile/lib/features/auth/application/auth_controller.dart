import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/providers/providers.dart';
import '../../../models/user_profile.dart';
import '../../../utils/app_logger.dart';
import '../data/auth_repository.dart';
import 'auth_state.dart';

const _sessionExpiredNotice = AppException(
  code: 'session_expired',
  message: 'Your session has expired. Please log in again.',
  statusCode: 401,
);

/// Owns the authentication state: Supabase session + the FastAPI-verified profile.
///
/// Supabase is the only identity system. After every Supabase sign-in/restore,
/// the profile is fetched from FastAPI with the access token; a successful
/// response proves FastAPI accepts the token, the account exists and is active.
class AuthController extends Notifier<AuthState> {
  StreamSubscription<AuthSessionEvent>? _events;
  bool _signingOut = false;

  AuthRepository get _auth => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    _events = _auth.events.listen(_onSessionEvent);
    ref.onDispose(() => _events?.cancel());
    // Defer so `state` is initialised before any state change.
    Future<void>.microtask(_restore);
    return const AuthState.initializing();
  }

  Future<void> _restore() async {
    if (_auth.hasSession) {
      await _bootstrap();
    } else {
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  // ------------------------------------------------------------ actions

  /// Throws [AppException] for credential and account problems.
  Future<void> signIn({required String email, required String password}) async {
    await _auth.signIn(email: email, password: password);
    await _bootstrap(rethrowRejection: true);
  }

  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final result = await _auth.signUp(email: email, password: password, fullName: fullName);
    if (!result.hasSession) return SignUpOutcome.emailVerificationRequired;
    await _bootstrap(rethrowRejection: true);
    return SignUpOutcome.signedIn;
  }

  Future<void> resendVerification(String email) => _auth.resendVerification(email);

  Future<void> retryBootstrap() async {
    state = const AuthState.initializing();
    await _bootstrap();
  }

  Future<void> signOut() async {
    // While the token still works: let features clean up (push token, ...). Best effort.
    try {
      await ref.read(beforeSignOutProvider)().timeout(const Duration(seconds: 5));
    } on Object catch (e) {
      AppLogger.error('Sign-out cleanup failed', e);
    }
    _signingOut = true;
    try {
      await _auth.signOut();
    } finally {
      _signingOut = false;
    }
    _clear();
  }

  Future<UserProfile> refreshProfile() async {
    final profile = await ref.read(profileRepositoryProvider).fetchProfile();
    state = state.copyWith(profile: profile);
    return profile;
  }

  /// Saves editable profile fields through FastAPI and updates local state.
  Future<UserProfile> updateProfile({String? fullName, String? languageCode}) async {
    final profile = await ref
        .read(profileRepositoryProvider)
        .updateProfile(fullName: fullName, languageCode: languageCode);
    state = state.copyWith(profile: profile);
    return profile;
  }

  /// Called by the API client when a token is rejected even after refreshing.
  void handleSessionExpired() {
    if (state.status == AuthStatus.unauthenticated) return;
    unawaited(_forceSignOut(_sessionExpiredNotice));
  }

  // ----------------------------------------------------------- internals

  void _onSessionEvent(AuthSessionEvent event) {
    // Supabase emits signedOut when the refresh token is revoked/expired.
    if (event == AuthSessionEvent.signedOut &&
        !_signingOut &&
        (state.status == AuthStatus.authenticated ||
            state.status == AuthStatus.bootstrapFailed)) {
      _clear(notice: _sessionExpiredNotice);
    }
  }

  Future<void> _bootstrap({bool rethrowRejection = false}) async {
    try {
      final profile = await ref.read(profileRepositoryProvider).fetchProfile();
      state = AuthState(status: AuthStatus.authenticated, profile: profile);
    } on AppException catch (e) {
      if (e.isNetworkProblem || (e.statusCode ?? 0) >= 500) {
        state = AuthState(status: AuthStatus.bootstrapFailed, error: e);
        return;
      }
      // 401 (after refresh), 403 account_disabled / profile_not_found, etc.
      AppLogger.error('Backend rejected the session', e);
      // During an interactive login the thrown error is shown by the form, so
      // no separate notice is left behind.
      await _forceSignOut(
        rethrowRejection ? null : (e.isUnauthorized ? _sessionExpiredNotice : e),
      );
      if (rethrowRejection) rethrow;
    }
  }

  Future<void> _forceSignOut(AppException? notice) async {
    _signingOut = true;
    try {
      await _auth.signOut();
    } finally {
      _signingOut = false;
    }
    _clear(notice: notice);
  }

  void _clear({AppException? notice}) {
    state = AuthState(status: AuthStatus.unauthenticated, notice: notice);
  }
}
