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

  /// Opens Google's sign-in in the browser. It returns once the browser is launched; the session
  /// arrives later, through the app's deep link, as a [AuthSessionEvent.signedIn] event. Throws
  /// `AppException` when the browser cannot be opened.
  Future<void> signInWithGoogle();

  Future<void> resendVerification(String email);

  Future<void> signOut();

  /// Checks [password] against the signed-in account's login without changing anything
  /// the user can see. Throws `invalid_credentials` when it is wrong.
  Future<void> verifyPassword({required String email, required String password});

  /// Changes the password. Supabase needs the current one as well (so a stolen session
  /// alone cannot take the account over).
  Future<void> changePassword({required String currentPassword, required String newPassword});

  /// Starts an email change: Supabase sends confirmation links and switches the address
  /// only after they are opened. Nothing changes immediately.
  Future<void> changeEmail(String newEmail);
}
