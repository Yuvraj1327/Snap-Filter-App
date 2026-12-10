import '../../../core/network/access_token_provider.dart';

enum AuthSessionEvent { signedIn, signedOut }

/// What happened after a successful sign-up request.
class SignUpResult {
  const SignUpResult({required this.hasSession});

  /// False when Supabase requires the user to confirm their email first.
  final bool hasSession;
}

/// Supabase Auth operations used by the app. Implementations throw
/// `AppException` only; callers never see SDK types.
abstract interface class AuthRepository implements AccessTokenProvider {
  /// True when a session was restored from secure local storage or created.
  bool get hasSession;

  /// Session changes: sign-in, sign-out and failed token refresh (signed out).
  Stream<AuthSessionEvent> get events;

  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String fullName,
  });

  Future<void> signIn({required String email, required String password});

  Future<void> resendVerification(String email);

  Future<void> signOut();
}
