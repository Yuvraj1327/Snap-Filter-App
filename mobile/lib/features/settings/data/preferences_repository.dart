import '../../../core/network/api_client.dart';
import '../domain/user_preferences.dart';

/// Saved preferences through FastAPI. Each call sends only the field being changed.
class PreferencesRepository {
  PreferencesRepository(this._api);

  final ApiClient _api;

  Future<UserPreferences> fetch() async =>
      UserPreferences.fromJson(await _api.getJson('/users/me/preferences'));

  Future<UserPreferences> update({String? theme, bool? pushEnabled}) async {
    final body = <String, dynamic>{
      'theme': ?theme,
      'push_enabled': ?pushEnabled,
    };
    return UserPreferences.fromJson(await _api.patchJson('/users/me/preferences', body: body));
  }
}
