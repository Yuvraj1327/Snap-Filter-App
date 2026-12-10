import '../../../core/errors/app_exception.dart';
import '../../../models/user_profile.dart';

enum AuthStatus {
  /// Restoring the stored session / contacting the API for the first time.
  initializing,
  unauthenticated,

  /// Signed in to Supabase and accepted by FastAPI; [AuthState.profile] is set.
  authenticated,

  /// Signed in to Supabase, but the API could not be reached to confirm it.
  /// The user is offered Retry or Log out (never left on a blank screen).
  bootstrapFailed,
}

class AuthState {
  const AuthState({
    required this.status,
    this.profile,
    this.notice,
    this.error,
  });

  const AuthState.initializing() : this(status: AuthStatus.initializing);

  final AuthStatus status;
  final UserProfile? profile;

  /// One-off reason shown on the login screen, e.g. code `session_expired`. Displayed
  /// through `errorText` so it follows the selected language.
  final AppException? notice;

  /// Set with [AuthStatus.bootstrapFailed].
  final AppException? error;

  bool get isAuthenticated => status == AuthStatus.authenticated;

  AuthState copyWith({UserProfile? profile}) =>
      AuthState(status: status, profile: profile ?? this.profile, notice: notice, error: error);
}

/// Result of a sign-up attempt for the UI.
enum SignUpOutcome { signedIn, emailVerificationRequired }
