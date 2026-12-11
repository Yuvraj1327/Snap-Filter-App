import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the chosen appearance is remembered on the device, so it applies before the
/// first frame and before sign-in.
abstract interface class ThemeStore {
  /// The saved mode, or null if the user never chose one (follow the system).
  ThemeMode? read();

  Future<void> write(ThemeMode mode);
}

/// Wire/storage names: the same `light` / `dark` / `system` the backend uses.
String themeModeName(ThemeMode mode) => switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };

ThemeMode? themeModeFromName(String? name) => switch (name) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => null,
    };

class SharedPreferencesThemeStore implements ThemeStore {
  SharedPreferencesThemeStore(this._prefs);

  static const key = 'app_theme_mode';

  final SharedPreferences _prefs;

  @override
  ThemeMode? read() => themeModeFromName(_prefs.getString(key));

  @override
  Future<void> write(ThemeMode mode) => _prefs.setString(key, themeModeName(mode));
}

/// Used when nothing else is wired (tests).
class InMemoryThemeStore implements ThemeStore {
  InMemoryThemeStore([this._mode]);

  ThemeMode? _mode;

  @override
  ThemeMode? read() => _mode;

  @override
  Future<void> write(ThemeMode mode) async => _mode = mode;
}
