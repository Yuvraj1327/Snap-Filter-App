/// Local-development convenience: lets a plain `flutter run` pick up `mobile/.env`.
///
/// The app's settings normally arrive at build time through
/// `--dart-define-from-file=.env`. Without that flag every value is empty and the app shows
/// "App configuration is missing". To make a plain `flutter run` work, `assets/env/app.env` is a
/// local link to `.env` (see `assets/env/README.md`); in a debug/profile run the app reads it and
/// uses its values **only for settings that no `--dart-define` provided**.
///
/// Never used in release builds. Nothing secret belongs in `.env` anyway: only the public Supabase
/// anon key and public client identifiers.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the linked copy of `.env` lives inside the app's assets.
const devEnvAsset = 'assets/env/app.env';

/// Parses dotenv text: `KEY=VALUE` per line, `#` comment lines and blank lines ignored, an optional
/// `export ` prefix, and one pair of surrounding quotes removed. The first `=` splits key and value
/// (values such as keys may contain `=`).
Map<String, String> parseEnvFile(String text) {
  final values = <String, String>{};
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    var line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('export ')) line = line.substring(7).trimLeft();
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim();
    var value = line.substring(eq + 1).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    if (RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(key)) values[key] = value;
  }
  return values;
}

/// Loads the linked `.env` for a local run. Returns an empty map in release builds, when the file is
/// not there (a fresh clone, CI) or when it cannot be read: a missing file is normal, not an error.
Future<Map<String, String>> loadDevEnvFile({
  AssetBundle? bundle,
  bool isRelease = kReleaseMode,
}) async {
  if (isRelease) return const {};
  try {
    return parseEnvFile(await (bundle ?? rootBundle).loadString(devEnvAsset));
  } on Object {
    return const {};
  }
}
