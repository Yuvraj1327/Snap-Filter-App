import 'package:shared_preferences/shared_preferences.dart';

/// Which filters the user marked as favourites on this device. There is no favourites API on the
/// server yet, so they are kept locally (they do not follow the account to another phone).
abstract interface class FavoritesStore {
  Set<String> read();

  Future<void> write(Set<String> ids);
}

class SharedPreferencesFavoritesStore implements FavoritesStore {
  SharedPreferencesFavoritesStore(this._prefs);

  static const key = 'favourite_filter_ids';

  final SharedPreferences _prefs;

  @override
  Set<String> read() => (_prefs.getStringList(key) ?? const <String>[]).toSet();

  @override
  Future<void> write(Set<String> ids) => _prefs.setStringList(key, ids.toList());
}

/// Used when nothing else is wired (tests).
class InMemoryFavoritesStore implements FavoritesStore {
  InMemoryFavoritesStore([Set<String>? initial]) : _ids = {...?initial};

  Set<String> _ids;

  @override
  Set<String> read() => {..._ids};

  @override
  Future<void> write(Set<String> ids) async => _ids = {...ids};
}
