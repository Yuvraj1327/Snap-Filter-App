import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../routing/app_routes.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_page_data.dart';
import 'onboarding_palette.dart';
import 'widgets/onboarding_button.dart';
import 'widgets/onboarding_page.dart';
import 'widgets/onboarding_page_indicator.dart';

/// The four first-launch pages: swipe or tap Next, Skip at any time, and the last page finishes.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _slide = Duration(milliseconds: 380);

  final _controller = PageController();
  final _pages = onboardingPages;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _page => _controller.hasClients ? (_controller.page ?? 0) : 0;

  int get _index => _page.round().clamp(0, _pages.length - 1);

  void _goTo(int index) {
    _controller.animateToPage(index, duration: _slide, curve: Curves.easeOutCubic);
  }

  void _next() {
    if (_index >= _pages.length - 1) {
      _finish();
    } else {
      _goTo(_index + 1);
    }
  }

  /// Saves that the onboarding is done (so it never shows again) and opens the app. A signed-out
  /// visitor is taken on to the login by the router's own rules.
  Future<void> _finish() async {
    final router = GoRouter.of(context);
    await ref.read(onboardingControllerProvider.notifier).complete();
    router.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final last = _pages.length - 1;

    return Theme(
      data: Theme.of(context).copyWith(brightness: Brightness.light),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final page = _page;
            final lower = page.floor().clamp(0, last);
            final upper = page.ceil().clamp(0, last);
            final t = page - lower;
            Color blend(Color Function(OnboardingPageData) pick) =>
                Color.lerp(pick(_pages[lower]), pick(_pages[upper]), t)!;

            return Scaffold(
              backgroundColor: Colors.white,
              body: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [blend((p) => p.topColor), blend((p) => p.bottomColor), Colors.white],
                    stops: const [0, 0.6, 1],
                  ),
                ),
                child: SafeArea(
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          Expanded(
                            child: PageView.builder(
                              controller: _controller,
                              itemCount: _pages.length,
                              itemBuilder: (context, i) =>
                                  OnboardingPage(data: _pages[i], delta: page - i),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(28, 4, 28, 24),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 420),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OnboardingPageIndicator(count: _pages.length, page: page),
                                    const SizedBox(height: 20),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OnboardingButton(
                                        label: switch (_index) {
                                          0 => l10n.onboardingGetStarted,
                                          final i when i == last => l10n.onboardingStartExploring,
                                          _ => l10n.onboardingNext,
                                        },
                                        onPressed: _next,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Positioned(
                        top: 4,
                        left: 8,
                        right: 8,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _Fade(
                              visible: _index > 0,
                              child: IconButton.filledTonal(
                                tooltip: l10n.onboardingBack,
                                onPressed: () => _goTo(_index - 1),
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.white.withValues(alpha: 0.8),
                                  foregroundColor: OnboardingPalette.navy,
                                ),
                                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                              ),
                            ),
                            _Fade(
                              visible: _index < last,
                              child: TextButton(
                                onPressed: _finish,
                                style: TextButton.styleFrom(
                                  foregroundColor: OnboardingPalette.navy,
                                  minimumSize: const Size(48, 48),
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  textStyle: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                child: Text(l10n.onboardingSkip),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Fades a control in/out and stops it from being tapped (or read out) while hidden.
class _Fade extends StatelessWidget {
  const _Fade({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(excluding: !visible, child: child),
      ),
    );
  }
}
