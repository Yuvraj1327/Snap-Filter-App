import 'package:shared_preferences/shared_preferences.dart';

/// Remembers on this device whether the first-launch onboarding has been completed (or skipped), so it
/// is shown only once.
abstract interface class OnboardingStore {
  bool get completed;

  Future<void> markCompleted();
}

class SharedPreferencesOnboardingStore implements OnboardingStore {
  SharedPreferencesOnboardingStore(this._prefs);

  static const key = 'onboarding_completed';

  final SharedPreferences _prefs;

  @override
  bool get completed => _prefs.getBool(key) ?? false;

  @override
  Future<void> markCompleted() => _prefs.setBool(key, true);
}

/// Used when nothing else is wired (tests).
class InMemoryOnboardingStore implements OnboardingStore {
  InMemoryOnboardingStore({bool completed = false}) : _completed = completed;

  bool _completed;

  @override
  bool get completed => _completed;

  @override
  Future<void> markCompleted() async => _completed = true;
}
