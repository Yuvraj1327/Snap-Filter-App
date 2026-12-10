import 'package:shared_preferences/shared_preferences.dart';

/// Where the chosen language is remembered on the device.
abstract interface class LocaleStore {
  /// The saved language code, or null if the user never chose one.
  String? read();

  /// Saves [code]; null clears it (back to "system default").
  Future<void> write(String? code);
}

class SharedPreferencesLocaleStore implements LocaleStore {
  SharedPreferencesLocaleStore(this._prefs);

  static const key = 'app_language_code';

  final SharedPreferences _prefs;

  @override
  String? read() => _prefs.getString(key);

  @override
  Future<void> write(String? code) async {
    if (code == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, code);
    }
  }
}
