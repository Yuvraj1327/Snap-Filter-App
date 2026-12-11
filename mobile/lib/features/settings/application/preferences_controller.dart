import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../domain/user_preferences.dart';
import 'theme_controller.dart';

/// The account's saved preferences (currently: whether push notifications are wanted).
/// The appearance has its own controller because it must work before sign-in.
final userPreferencesProvider =
    AsyncNotifierProvider<UserPreferencesController, UserPreferences>(UserPreferencesController.new);

class UserPreferencesController extends AsyncNotifier<UserPreferences> {
  @override
  Future<UserPreferences> build() => ref.read(preferencesRepositoryProvider).fetch();

  /// Applies the switch at once and rolls it back if the account could not be updated.
  /// Throws the [AppException] so the screen can say why.
  Future<void> setPushEnabled(bool enabled) async {
    final previous = state.asData?.value;
    if (previous == null) return;
    state = AsyncData(previous.copyWith(pushEnabled: enabled));
    try {
      state = AsyncData(await ref.read(preferencesRepositoryProvider).update(pushEnabled: enabled));
    } on AppException {
      state = AsyncData(previous);
      rethrow;
    }
  }
}
