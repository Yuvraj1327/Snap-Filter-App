import 'package:shared_preferences/shared_preferences.dart';

/// Remembers which backend device record this install registered, so it can be
/// updated when the push token changes and removed at logout.
abstract interface class DeviceStore {
  String? readDeviceId();
  Future<void> writeDeviceId(String? id);
}

class SharedPreferencesDeviceStore implements DeviceStore {
  SharedPreferencesDeviceStore(this._prefs);

  static const key = 'push_device_id';

  final SharedPreferences _prefs;

  @override
  String? readDeviceId() => _prefs.getString(key);

  @override
  Future<void> writeDeviceId(String? id) async {
    if (id == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, id);
    }
  }
}

class InMemoryDeviceStore implements DeviceStore {
  String? _id;

  @override
  String? readDeviceId() => _id;

  @override
  Future<void> writeDeviceId(String? id) async => _id = id;
}
