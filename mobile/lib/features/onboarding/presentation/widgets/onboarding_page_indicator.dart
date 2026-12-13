import 'package:flutter/material.dart';

import '../../../../core/l10n/l10n.dart';
import '../onboarding_palette.dart';

/// The row of dots; the current one stretches into a pill. Reads out "Page 2 of 4" for screen
/// readers instead of four anonymous dots.
class OnboardingPageIndicator extends StatelessWidget {
  const OnboardingPageIndicator({required this.count, required this.page, super.key});

  final int count;
  final double page;

  @override
  Widget build(BuildContext context) {
    final current = page.round().clamp(0, count - 1);
    return Semantics(
      label: context.l10n.onboardingPageOf(current + 1, count),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: i == current ? 28 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == current ? OnboardingPalette.accent : OnboardingPalette.inactiveDot,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
        ],
      ),
    );
  }
}
