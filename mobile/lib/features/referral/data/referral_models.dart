/// `GET /referrals/me`.
class ReferralInfo {
  const ReferralInfo({
    required this.referralCode,
    required this.totalReferred,
    required this.wasReferred,
  });

  factory ReferralInfo.fromJson(Map<String, dynamic> json) => ReferralInfo(
        referralCode: json['referral_code'] as String? ?? '',
        totalReferred: (json['total_referred'] as num?)?.toInt() ?? 0,
        wasReferred: json['was_referred'] as bool? ?? false,
      );

  final String referralCode;
  final int totalReferred;

  /// This account has already applied someone's code (allowed once).
  final bool wasReferred;
}

/// One person who joined with my code. The backend deliberately returns no
/// name or email, only when they joined.
class ReferralEntry {
  const ReferralEntry({required this.id, required this.createdAt});

  factory ReferralEntry.fromJson(Map<String, dynamic> json) => ReferralEntry(
        id: json['id'] as String,
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      );

  final String id;
  final DateTime? createdAt;
}
