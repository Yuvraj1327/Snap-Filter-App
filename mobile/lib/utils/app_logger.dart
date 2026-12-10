import 'package:flutter/foundation.dart';

/// Thin logging wrapper so the implementation can be swapped (e.g. for crash
/// reporting) without touching call sites. Never log tokens or personal data.
abstract final class AppLogger {
  static void info(String message) {
    if (kDebugMode) debugPrint('[INFO] $message');
  }

  static void error(String message, [Object? error, StackTrace? stackTrace]) {
    if (kDebugMode) {
      debugPrint('[ERROR] $message${error != null ? ' — $error' : ''}');
      if (stackTrace != null) debugPrint(stackTrace.toString());
    }
  }
}
