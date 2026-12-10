/// The signed-in user's profile as returned by `GET /api/v1/users/me/profile`.
/// Field names follow the backend's `ProfileOut` schema.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.fullName,
    required this.languageCode,
    required this.referralCode,
    required this.createdAt,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String,
        email: json['email'] as String?,
        fullName: json['full_name'] as String?,
        languageCode: json['language_code'] as String? ?? 'en',
        referralCode: json['referral_code'] as String? ?? '',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      );

  final String id;
  final String? email;
  final String? fullName;
  final String languageCode;
  final String referralCode;
  final DateTime? createdAt;

  /// Name to show in the UI; falls back to the email's local part.
  String get displayName => displayNameOrNull ?? 'there';

  /// Like [displayName] but null when there is neither a name nor an email, so the
  /// UI can show a localized fallback instead.
  String? get displayNameOrNull {
    final name = fullName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final mail = email;
    if (mail != null && mail.contains('@')) return mail.split('@').first;
    return null;
  }

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    final letters = parts.take(2).map((p) => p.isEmpty ? '' : p[0]).join();
    return letters.toUpperCase();
  }
}
