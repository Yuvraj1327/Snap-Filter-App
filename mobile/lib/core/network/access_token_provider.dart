/// Source of the Supabase access token for API calls. Abstracted so the API
/// client does not depend on the Supabase SDK and can be tested in isolation.
abstract interface class AccessTokenProvider {
  /// The current access token, or null when signed out.
  String? get accessToken;

  /// Forces a session refresh and returns the new token, or null when the
  /// session can no longer be refreshed (expired/revoked refresh token).
  Future<String?> refresh();
}
