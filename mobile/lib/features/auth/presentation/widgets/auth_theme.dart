import 'package:flutter/material.dart';

import '../../../../theme/app_theme.dart';

/// The light-blue / white / navy look of the Log in and Sign up screens. It is fixed on purpose: the
/// header artwork is drawn on light blue, so these screens stay light even in dark mode.
abstract final class AuthPalette {
  static const Color navy = Color(0xFF0B1B4D);
  static const Color accent = Color(0xFF0A74E8);
  static const Color body = Color(0xFF4A5578);
  static const Color fieldFill = Color(0xFFEEF4FB);
  static const Color fieldBorder = Color(0xFFD3E2F3);
  static const Color topColor = Color(0xFFDDF0FD);
  static const Color middleColor = Color(0xFFEAF4FE);
}

/// The app's light theme with the fields, buttons and links restyled for the auth screens. Everything
/// inside keeps using the shared widgets (text field, button); only their look changes here.
ThemeData authTheme() {
  final base = AppTheme.light;
  final fieldShape = BorderRadius.circular(18);
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: fieldShape,
        borderSide: BorderSide(color: color, width: width),
      );

  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: AuthPalette.accent, onSurface: AuthPalette.navy),
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        color: AuthPalette.navy,
        fontSize: 26,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(color: AuthPalette.body, fontSize: 14),
      // What the user types in a field.
      bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 15),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AuthPalette.fieldFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      labelStyle: const TextStyle(color: AuthPalette.body, fontSize: 14.5),
      prefixIconColor: AuthPalette.body,
      suffixIconColor: AuthPalette.body,
      border: border(AuthPalette.fieldBorder),
      enabledBorder: border(AuthPalette.fieldBorder),
      disabledBorder: border(AuthPalette.fieldBorder),
      focusedBorder: border(AuthPalette.accent, 2),
      errorBorder: border(base.colorScheme.error),
      focusedErrorBorder: border(base.colorScheme.error, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AuthPalette.accent,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(58),
        shape: const StadiumBorder(),
        elevation: 4,
        shadowColor: const Color(0x590A74E8),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AuthPalette.accent,
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
      ),
    ),
  );
}
