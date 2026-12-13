import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/l10n.dart';
import '../home_actions.dart';

/// The hero banner. The picture already carries the headline and the "Try Your Look Now" button, so
/// it is shown at its own proportions (never stretched) and the whole banner opens the camera.
class HomeBanner extends ConsumerWidget {
  const HomeBanner({super.key});

  static const asset = 'assets/images/home/home_banner.webp';
  static const aspectRatio = 2172 / 724;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = context.l10n.homeTryNow;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [BoxShadow(color: Color(0x1A0A74E8), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: AspectRatio(
            aspectRatio: aspectRatio,
            child: Semantics(
              button: true,
              label: label,
              excludeSemantics: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(asset, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: const Key('home-banner'),
                      onTap: () => openCamera(context, ref),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
