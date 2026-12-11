import 'package:flutter/material.dart';

/// Single place to configure branding: the colour seed and the logo asset
/// (declared under `flutter: assets:` in pubspec.yaml). The launcher icons and the
/// launch screens are generated from the same logo; see docs/brand/.
abstract final class AppBranding {
  /// Placeholder seed colour; the full colour scheme derives from it.
  static const Color seedColor = Color(0xFF6C4DFF);

  /// The New Looks logo (transparent background).
  static const String logoAsset = 'assets/images/logo.png';
}
