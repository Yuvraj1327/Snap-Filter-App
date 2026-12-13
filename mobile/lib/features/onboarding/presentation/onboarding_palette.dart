import 'package:flutter/painting.dart';

/// The onboarding's own light-blue / white / navy look. It is fixed on purpose: the artwork is drawn
/// on light blue, so it stays that way even when the app is in dark mode.
abstract final class OnboardingPalette {
  static const Color navy = Color(0xFF0B1B4D);
  static const Color accent = Color(0xFF0A74E8);
  static const Color accentDeep = Color(0xFF0A5FD0);
  static const Color body = Color(0xFF4A5578);
  static const Color inactiveDot = Color(0x330A74E8);
}
