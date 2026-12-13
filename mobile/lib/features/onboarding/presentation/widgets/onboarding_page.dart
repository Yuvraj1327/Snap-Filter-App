import 'package:flutter/material.dart';

import '../../../../core/l10n/l10n.dart';
import '../../domain/onboarding_page_data.dart';
import '../onboarding_palette.dart';
import 'onboarding_title.dart';

/// One page: the artwork on top (full width, melting into the background) and the words below.
///
/// [delta] is how far this page is from the centre while swiping (0 = centred, ±1 = a full page
/// away); the words glide and fade with it so the swipe feels layered rather than flat.
class OnboardingPage extends StatelessWidget {
  const OnboardingPage({required this.data, required this.delta, super.key});

  final OnboardingPageData data;
  final double delta;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        // The artwork keeps its shape but never takes more than about half the page, so the words
        // always fit on short phones.
        final artHeight = (width * data.aspect).clamp(0.0, height * 0.52);
        final titleSize = (width * 0.088).clamp(26.0, 40.0);
        final shown = (1 - delta.abs()).clamp(0.0, 1.0);

        return Column(
          children: [
            SizedBox(
              width: width,
              height: artHeight,
              child: ShaderMask(
                // Softens the bottom edge when a short screen has to crop the artwork.
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black, Colors.black, Colors.transparent],
                  stops: [0, 0.86, 1],
                ).createShader(rect),
                blendMode: BlendMode.dstIn,
                child: Image.asset(
                  data.asset,
                  width: width,
                  height: artHeight,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  excludeFromSemantics: true,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
            Expanded(
              child: Transform.translate(
                offset: Offset(-delta * width * 0.18, 0),
                child: Opacity(
                  opacity: shown,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(28, 8, 28, 12),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OnboardingTitle(text: data.title(l10n), fontSize: titleSize),
                            if (data.underline) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: 56,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: OnboardingPalette.accent,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Text(
                              data.subtitle(l10n),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: (width * 0.043).clamp(15.0, 19.0),
                                height: 1.45,
                                color: OnboardingPalette.body,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
