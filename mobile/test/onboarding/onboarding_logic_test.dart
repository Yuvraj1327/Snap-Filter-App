import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_filter_app/features/auth/application/auth_state.dart';
import 'package:snap_filter_app/features/onboarding/application/onboarding_controller.dart';
import 'package:snap_filter_app/features/onboarding/data/onboarding_store.dart';
import 'package:snap_filter_app/features/onboarding/presentation/widgets/onboarding_title.dart';
import 'package:snap_filter_app/routing/app_router.dart';
import 'package:snap_filter_app/routing/app_routes.dart';

class _FailingStore implements OnboardingStore {
  @override
  bool get completed => false;

  @override
  Future<void> markCompleted() => throw StateError('disk full');
}

void main() {
  group('SharedPreferencesOnboardingStore', () {
    test('starts not completed, then remembers it across app launches', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = SharedPreferencesOnboardingStore(prefs);
      expect(store.completed, isFalse);

      await store.markCompleted();
      expect(store.completed, isTrue);
      // A new store over the same preferences (= the next launch) sees it.
      expect(SharedPreferencesOnboardingStore(prefs).completed, isTrue);
    });

    test('reads a previously saved flag', () async {
      SharedPreferences.setMockInitialValues({SharedPreferencesOnboardingStore.key: true});
      final prefs = await SharedPreferences.getInstance();
      expect(SharedPreferencesOnboardingStore(prefs).completed, isTrue);
    });
  });

  group('OnboardingController', () {
    ProviderContainer build(OnboardingStore store) {
      final c = ProviderContainer(overrides: [onboardingStoreProvider.overrideWithValue(store)]);
      addTearDown(c.dispose);
      return c;
    }

    test('default (no override) is "already completed" so other screens are unaffected', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(onboardingControllerProvider), isTrue);
    });

    test('first launch is not completed; complete() saves and flips the state', () async {
      final store = InMemoryOnboardingStore();
      final c = build(store);
      expect(c.read(onboardingControllerProvider), isFalse);

      await c.read(onboardingControllerProvider.notifier).complete();
      expect(c.read(onboardingControllerProvider), isTrue);
      expect(store.completed, isTrue);
    });

    test('a failing save still lets the user in', () async {
      final c = build(_FailingStore());
      await c.read(onboardingControllerProvider.notifier).complete();
      expect(c.read(onboardingControllerProvider), isTrue);
    });
  });

  group('authRedirect with onboarding', () {
    test('first launch, signed out: everything goes to the onboarding', () {
      for (final p in [AppRoutes.login, AppRoutes.signUp, AppRoutes.home, AppRoutes.language]) {
        expect(
          authRedirect(AuthStatus.unauthenticated, p, onboardingPending: true),
          AppRoutes.onboarding,
          reason: p,
        );
      }
      expect(
        authRedirect(AuthStatus.unauthenticated, AppRoutes.onboarding, onboardingPending: true),
        isNull,
      );
    });

    test('after onboarding, signed out: onboarding is gone, the normal rules apply', () {
      expect(authRedirect(AuthStatus.unauthenticated, AppRoutes.onboarding), AppRoutes.login);
      expect(authRedirect(AuthStatus.unauthenticated, AppRoutes.login), isNull);
      expect(authRedirect(AuthStatus.unauthenticated, AppRoutes.home), AppRoutes.login);
    });

    test('a signed-in user never sees the onboarding', () {
      expect(authRedirect(AuthStatus.authenticated, AppRoutes.onboarding), AppRoutes.home);
      expect(
        authRedirect(AuthStatus.authenticated, AppRoutes.onboarding, onboardingPending: true),
        AppRoutes.home,
      );
      expect(authRedirect(AuthStatus.authenticated, AppRoutes.profile, onboardingPending: true), isNull);
    });

    test('while the session loads, the splash stays first even on first launch', () {
      expect(
        authRedirect(AuthStatus.initializing, AppRoutes.onboarding, onboardingPending: true),
        AppRoutes.splash,
      );
      expect(authRedirect(AuthStatus.initializing, AppRoutes.splash, onboardingPending: true), isNull);
    });
  });

  group('parseOnboardingTitle', () {
    test('marks *accent* words', () {
      expect(parseOnboardingTitle('Find Your *New Look*'), [
        (text: 'Find Your ', accent: false),
        (text: 'New Look', accent: true),
      ]);
      expect(parseOnboardingTitle('See It. *Try It.* Love It.').map((r) => r.accent), [false, true, false]);
    });

    test('an unmatched asterisk keeps the text as it is', () {
      expect(parseOnboardingTitle('Oops *broken'), [(text: 'Oops *broken', accent: false)]);
    });
  });
}
