import '../../../core/network/api_client.dart';
import '../../../models/user_profile.dart';

/// Profile access through FastAPI (`/api/v1/users/me/profile`). The backend is
/// the only writer; the app never talks to the profiles table directly.
class ProfileRepository {
  ProfileRepository(this._api);

  final ApiClient _api;

  /// Also serves as the "verify my token against FastAPI" call after login.
  Future<UserProfile> fetchProfile() async =>
      UserProfile.fromJson(await _api.getJson('/users/me/profile'));

  /// Sends only the fields the backend allows users to edit (`full_name`,
  /// `language_code`); role and other fields are rejected server-side.
  Future<UserProfile> updateProfile({String? fullName, String? languageCode}) async {
    final body = <String, dynamic>{
      'full_name': ?fullName,
      'language_code': ?languageCode,
    };
    return UserProfile.fromJson(
      await _api.patchJson('/users/me/profile', body: body),
    );
  }
}
