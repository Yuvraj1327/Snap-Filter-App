import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../data/purchase_service.dart';
import '../data/subscription_models.dart';
import '../data/subscription_repository.dart';

final subscriptionRepositoryProvider = Provider<SubscriptionRepository>(
  (ref) => SubscriptionRepository(ref.watch(apiClientProvider)),
);

/// The device's store. Inert by default (tests); `main()` supplies [InAppPurchaseService].
final purchaseServiceProvider =
    Provider<PurchaseService>((ref) => const UnavailablePurchaseService());

/// `android` or `ios`: the platform value the backend expects.
final purchasePlatformProvider = Provider<String>((ref) => ref.watch(appPlatformProvider));

final subscriptionPlansProvider = FutureProvider.autoDispose<List<SubscriptionPlan>>(
  (ref) => ref.watch(subscriptionRepositoryProvider).plans(),
);

/// Whether the account has a valid subscription right now (decided by the backend).
final subscriptionStatusProvider = FutureProvider.autoDispose<SubscriptionStatusInfo>(
  (ref) => ref.watch(subscriptionRepositoryProvider).status(),
);

final subscriptionHistoryProvider = FutureProvider.autoDispose<List<UserSubscription>>(
  (ref) => ref.watch(subscriptionRepositoryProvider).history(),
);
