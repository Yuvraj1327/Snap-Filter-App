import 'package:flutter/widgets.dart';

/// Spacing / radius scale used across the UI.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const double radius = 14;

  /// Max content width so forms stay readable on tablets / wide screens.
  static const double maxContentWidth = 440;

  static const EdgeInsets screenPadding =
      EdgeInsets.symmetric(horizontal: lg, vertical: lg);
}
