import '../../../core/network/api_client.dart';
import 'subscription_models.dart';

/// Subscription access through FastAPI. A subscription only ever becomes active
/// when the backend has verified the purchase with Google Play / the App Store.
class SubscriptionRepository {
  SubscriptionRepository(this._api);

  final ApiClient _api;

  Future<List<SubscriptionPlan>> plans() async {
    final json = await _api.getJson('/subscription-plans', query: {'page_size': 100});
    final items = (json['items'] as List<dynamic>? ?? const [])
        .map((e) => SubscriptionPlan.fromJson(e as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return items;
  }

  Future<SubscriptionStatusInfo> status() async =>
      SubscriptionStatusInfo.fromJson(await _api.getJson('/subscriptions/me/status'));

  Future<List<UserSubscription>> history() async {
    final json = await _api.getJson('/subscriptions/me', query: {'page_size': 100});
    return [
      for (final i in json['items'] as List<dynamic>? ?? const [])
        UserSubscription.fromJson(i as Map<String, dynamic>),
    ];
  }

  /// Sends the store's proof of purchase for the backend to check with the store.
  /// Throws `AppException` when the backend (or the store) rejects it.
  Future<UserSubscription> verifyPurchase({
    required String platform,
    required String productId,
    required String proof,
  }) async {
    final json = await _api.postJson('/subscriptions/verify-purchase', body: {
      'platform': platform,
      'product_id': productId,
      'purchase_token': proof,
    });
    return UserSubscription.fromJson(json);
  }
}
