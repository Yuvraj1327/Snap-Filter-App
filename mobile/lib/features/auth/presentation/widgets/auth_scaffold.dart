import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../constants/app_constants.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../shared/widgets/brand_mark.dart';
import 'auth_theme.dart';

/// Page frame of the Log in and Sign up screens: the blue wave background, the logo with the app
/// name and tagline centred at the top, and the form below it.
///
/// Scrolls, so it stays usable on small phones, with the keyboard open, in landscape and on tablets.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({required this.child, this.onBack, super.key});

  /// The form.
  final Widget child;

  /// Shows a back arrow at the top left when set.
  final VoidCallback? onBack;

  static const background = 'assets/images/auth/auth_bg.webp';

  @override
  Widget build(BuildContext context) {
    // Keeps the last line clear of the dark waves at the bottom of the background.
    final bottomGap = MediaQuery.sizeOf(context).height * 0.06;
    return Theme(
      data: authTheme(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: AuthPalette.middleColor,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                background,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                excludeFromSemantics: true,
                filterQuality: FilterQuality.medium,
              ),
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: CustomScrollView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverToBoxAdapter(child: _Header(onBack: onBack)),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + bottomGap),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: _FormCard(child: child),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandMark(size: 72),
                const SizedBox(height: 8),
                Text(
                  AppConstants.appName,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    height: 1.2,
                    color: AuthPalette.navy,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${context.l10n.authTagline} ✨',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.2,
                    color: AuthPalette.body,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (onBack != null)
          Positioned(
            left: 4,
            top: 4,
            child: BackButton(color: AuthPalette.navy, onPressed: onBack),
          ),
      ],
    );
  }
}

/// The visible rounded box the form sits in: soft white glass with a light border and a blue glow.
class _FormCard extends StatelessWidget {
  const _FormCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: Colors.white.withValues(alpha: 0.95), width: 1.5),
        boxShadow: const [
          BoxShadow(color: Color(0x290A74E8), blurRadius: 28, offset: Offset(0, 10)),
        ],
      ),
      child: child,
    );
  }
}
