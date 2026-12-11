/// The account-level preferences saved by the backend (`/users/me/preferences`).
///
/// Customer preferences only: the admin panel keeps its own, separate ones.
class UserPreferences {
  const UserPreferences({required this.theme, required this.pushEnabled});

  factory UserPreferences.fromJson(Map<String, dynamic> json) => UserPreferences(
        theme: json['theme'] as String? ?? 'system',
        pushEnabled: json['push_enabled'] as bool? ?? true,
      );

  /// `light`, `dark` or `system`.
  final String theme;

  /// False = the account receives no push notifications (the in-app inbox still fills up).
  final bool pushEnabled;

  UserPreferences copyWith({String? theme, bool? pushEnabled}) =>
      UserPreferences(theme: theme ?? this.theme, pushEnabled: pushEnabled ?? this.pushEnabled);
}
