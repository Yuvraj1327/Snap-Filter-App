import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../camera/data/camera_kit_bridge.dart';

/// The Snap Lenses the camera loaded last time. Camera Kit can only list Lenses while its camera session is
/// open, so Explore (which must not open the camera) shows this remembered list instead. It is only a
/// display cache: applying a Lens always goes through Camera Kit, which fetches the real Lens.
abstract interface class SnapLensCache {
  List<SnapLens> read();

  Future<void> write(List<SnapLens> lenses);
}

class SharedPreferencesSnapLensCache implements SnapLensCache {
  SharedPreferencesSnapLensCache(this._prefs);

  static const key = 'snap_lens_cache_v1';
  final SharedPreferences _prefs;

  @override
  List<SnapLens> read() {
    final raw = _prefs.getString(key);
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List<dynamic>)
          if (e is Map && e['id'] is String && e['groupId'] is String)
            SnapLens(
              id: e['id'] as String,
              groupId: e['groupId'] as String,
              name: (e['name'] as String?) ?? e['id'] as String,
              iconUrl: e['iconUrl'] as String?,
            ),
      ];
    } on Object {
      return const []; // a damaged cache is simply empty
    }
  }

  @override
  Future<void> write(List<SnapLens> lenses) => _prefs.setString(
        key,
        jsonEncode([
          for (final l in lenses) {'id': l.id, 'groupId': l.groupId, 'name': l.name, 'iconUrl': l.iconUrl},
        ]),
      );
}

class InMemorySnapLensCache implements SnapLensCache {
  InMemorySnapLensCache([List<SnapLens>? initial]) : _lenses = [...?initial];

  List<SnapLens> _lenses;

  @override
  List<SnapLens> read() => [..._lenses];

  @override
  Future<void> write(List<SnapLens> lenses) async => _lenses = [...lenses];
}
