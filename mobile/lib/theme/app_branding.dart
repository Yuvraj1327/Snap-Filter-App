import 'package:flutter/material.dart';

/// Single place to configure branding. No logo or brand assets exist yet: the
/// client supplies them later. To rebrand, change [seedColor] and, once a logo
/// asset is available, set [logoAsset] (declared under `flutter: assets:`).
abstract final class AppBranding {
  /// Placeholder seed colour; the full colour scheme derives from it.
  static const Color seedColor = Color(0xFF6C4DFF);

  /// e.g. 'assets/images/logo.png'. Null shows a monogram placeholder.
  static const String? logoAsset = null;
}
