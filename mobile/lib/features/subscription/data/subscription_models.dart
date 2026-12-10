import 'package:flutter/foundation.dart';

/// A plan as listed by `GET /subscription-plans`. Prices and product ids come
/// from the backend (admin-managed), never from the app.
@immutable
class SubscriptionPlan {
  const SubscriptionPlan({
    required this.id,
    required this.name,
    required this.description,
    required this.priceAmount,
    required this.currencyCode,
    required this.durationDays,
    required this.androidProductId,
    required this.iosProductId,
    required this.sortOrder,
  });

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) => SubscriptionPlan(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        priceAmount: (json['price_amount'] as num?)?.toDouble() ?? 0,
        currencyCode: json['currency_code'] as String? ?? '',
        durationDays: (json['duration_days'] as num?)?.toInt() ?? 0,
        androidProductId: json['android_product_id'] as String?,
        iosProductId: json['ios_product_id'] as String?,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String name;
  final String? description;

  /// The price the admin recorded. The store's own localized price is what the
  /// customer is actually charged and is shown in preference to this.
  final double priceAmount;
  final String currencyCode;
  final int durationDays;
  final String? androidProductId;
  final String? iosProductId;
  final int sortOrder;

  /// The store product to buy on [platform] (`android` / `ios`), if configured.
  String? productIdFor(String platform) => platform == 'ios' ? iosProductId : androidProductId;
}

/// One entry of `GET /subscriptions/me` (and the current one in `/me/status`).
@immutable
class UserSubscription {
  const UserSubscription({
    required this.id,
    required this.planId,
    required this.planName,
    required this.status,
    required this.isValid,
    required this.source,
    required this.platform,
    required this.startsAt,
    required this.expiresAt,
    required this.cancelledAt,
  });

  factory UserSubscription.fromJson(Map<String, dynamic> json) => UserSubscription(
        id: json['id'] as String,
        planId: json['plan_id'] as String? ?? '',
        planName: json['plan_name'] as String? ?? '',
        status: json['status'] as String? ?? 'expired',
        isValid: json['is_valid'] as bool? ?? false,
        source: json['source'] as String? ?? 'store',
        platform: json['platform'] as String?,
        startsAt: DateTime.tryParse(json['starts_at'] as String? ?? ''),
        expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? ''),
        cancelledAt: DateTime.tryParse(json['cancelled_at'] as String? ?? ''),
      );

  final String id;
  final String planId;
  final String planName;

  /// `active`, `cancelled` (still valid until [expiresAt]) or `expired`.
  final String status;

  /// Decided by the backend from the verified expiry: the only thing that grants access.
  final bool isValid;
  final String source;
  final String? platform;
  final DateTime? startsAt;
  final DateTime? expiresAt;
  final DateTime? cancelledAt;
}

@immutable
class SubscriptionStatusInfo {
  const SubscriptionStatusInfo({required this.isSubscribed, required this.subscription});

  factory SubscriptionStatusInfo.fromJson(Map<String, dynamic> json) {
    final sub = json['subscription'];
    return SubscriptionStatusInfo(
      isSubscribed: json['is_subscribed'] as bool? ?? false,
      subscription: sub is Map<String, dynamic> ? UserSubscription.fromJson(sub) : null,
    );
  }

  final bool isSubscribed;
  final UserSubscription? subscription;
}
