import '../../../core/network/api_client.dart';
import 'referral_models.dart';

/// Referral access through FastAPI. All rules (no self-referral, one code per
/// account, valid codes only) are enforced by the backend; the app only displays
/// the result and never writes referral records itself.
class ReferralRepository {
  ReferralRepository(this._api);

  final ApiClient _api;

  Future<ReferralInfo> info() async => ReferralInfo.fromJson(await _api.getJson('/referrals/me'));

  Future<List<ReferralEntry>> history({int pageSize = 100}) async {
    final json = await _api.getJson('/referrals/me/history', query: {'page_size': pageSize});
    final items = json['items'] as List<dynamic>? ?? const [];
    return [for (final i in items) ReferralEntry.fromJson(i as Map<String, dynamic>)];
  }

  Future<bool> validate(String code) async {
    final json = await _api.postJson('/referrals/validate', body: {'code': code.trim()});
    return json['valid'] as bool? ?? false;
  }

  /// Throws `AppException` with the backend's code (`invalid_referral_code`,
  /// `self_referral`, `referral_already_applied`, ...).
  Future<void> apply(String code) async {
    await _api.postJson('/referrals/apply', body: {'code': code.trim()});
  }
}
