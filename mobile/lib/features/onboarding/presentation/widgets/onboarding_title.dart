import 'package:flutter/material.dart';

import '../onboarding_palette.dart';

/// Splits `Find Your *New Look*` into navy and blue (accent) runs. An unmatched asterisk is kept as
/// plain text, so a translation slip never hides words.
List<({String text, bool accent})> parseOnboardingTitle(String source) {
  final parts = source.split('*');
  if (parts.length.isEven) return [(text: source, accent: false)];
  return [
    for (var i = 0; i < parts.length; i++)
      if (parts[i].isNotEmpty) (text: parts[i], accent: i.isOdd),
  ];
}

/// The two-tone page title.
class OnboardingTitle extends StatelessWidget {
  const OnboardingTitle({required this.text, required this.fontSize, super.key});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      fontSize: fontSize,
      height: 1.16,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
      color: OnboardingPalette.navy,
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          for (final run in parseOnboardingTitle(text))
            TextSpan(
              text: run.text,
              style: run.accent ? base.copyWith(color: OnboardingPalette.accent) : null,
            ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
