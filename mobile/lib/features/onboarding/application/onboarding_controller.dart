import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../utils/app_logger.dart';
import '../data/onboarding_store.dart';

/// Overridden in `main()` with the real store (and in onboarding tests).
///
/// The default says "already completed", so tests of every other screen start straight at the
/// normal flow instead of the onboarding.
final onboardingStoreProvider = Provider<OnboardingStore>(
  (ref) => InMemoryOnboardingStore(completed: true),
);

/// `true` once the onboarding has been finished or skipped. The router reads it to decide whether a
/// first-time visitor is sent to the onboarding.
final onboardingControllerProvider = NotifierProvider<OnboardingController, bool>(OnboardingController.new);

class OnboardingController extends Notifier<bool> {
  OnboardingStore get _store => ref.read(onboardingStoreProvider);

  @override
  bool build() => _store.completed;

  /// Finishes (or skips) the onboarding. The app moves on at once; failing to save only means the
  /// onboarding may be shown again next launch.
  Future<void> complete() async {
    state = true;
    try {
      await _store.markCompleted();
    } on Object catch (e, st) {
      AppLogger.error('Could not save that the onboarding is completed', e, st);
    }
  }
}
