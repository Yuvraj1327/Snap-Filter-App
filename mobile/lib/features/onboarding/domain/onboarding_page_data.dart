import 'package:flutter/painting.dart';

import '../../../l10n/generated/app_localizations.dart';

/// One onboarding page: its artwork and its (localized) words.
///
/// The artwork is cropped from the supplied designs without their text, buttons or dots; those are
/// real widgets (translated, accessible and working).
class OnboardingPageData {
  const OnboardingPageData({
    required this.asset,
    required this.aspect,
    required this.topColor,
    required this.bottomColor,
    required this.title,
    required this.subtitle,
    this.underline = false,
  });

  final String asset;

  /// Image height divided by width, used to reserve the right space before the image loads.
  final double aspect;

  /// The colour of the artwork's top and bottom edges. The page background runs between them, so the
  /// faded artwork melts into it.
  final Color topColor;
  final Color bottomColor;

  /// The title marks its accent (blue) words with asterisks: `Find Your *New Look*`.
  final String Function(AppLocalizations l10n) title;
  final String Function(AppLocalizations l10n) subtitle;

  /// A hand-drawn style line under the title (pages 1 and 2 of the design).
  final bool underline;
}

/// The four pages, in order.
final List<OnboardingPageData> onboardingPages = [
  OnboardingPageData(
    asset: 'assets/images/onboarding/onboarding_1.webp',
    aspect: 830 / 1086,
    topColor: const Color(0xFFDDF0FD),
    bottomColor: const Color(0xFFCDEAFD),
    title: (l) => l.onboardingTitle1,
    subtitle: (l) => l.onboardingSubtitle1,
    underline: true,
  ),
  OnboardingPageData(
    asset: 'assets/images/onboarding/onboarding_2.webp',
    aspect: 860 / 1086,
    topColor: const Color(0xFFD4ECFE),
    bottomColor: const Color(0xFFDFF1FD),
    title: (l) => l.onboardingTitle2,
    subtitle: (l) => l.onboardingSubtitle2,
    underline: true,
  ),
  OnboardingPageData(
    asset: 'assets/images/onboarding/onboarding_3.webp',
    aspect: 980 / 941,
    topColor: const Color(0xFFE1F1FE),
    bottomColor: const Color(0xFFEDF5FD),
    title: (l) => l.onboardingTitle3,
    subtitle: (l) => l.onboardingSubtitle3,
  ),
  OnboardingPageData(
    asset: 'assets/images/onboarding/onboarding_4.webp',
    aspect: 873 / 1024,
    topColor: const Color(0xFFDBEFFD),
    bottomColor: const Color(0xFFE5F3FD),
    title: (l) => l.onboardingTitle4,
    subtitle: (l) => l.onboardingSubtitle4,
  ),
];
