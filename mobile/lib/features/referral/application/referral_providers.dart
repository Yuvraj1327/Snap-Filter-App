import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../data/referral_models.dart';
import '../data/referral_repository.dart';

final referralRepositoryProvider = Provider<ReferralRepository>(
  (ref) => ReferralRepository(ref.watch(apiClientProvider)),
);

/// The signed-in user's code and counts. Re-fetched each time the screen opens.
final referralInfoProvider = FutureProvider.autoDispose<ReferralInfo>(
  (ref) => ref.watch(referralRepositoryProvider).info(),
);

final referralHistoryProvider = FutureProvider.autoDispose<List<ReferralEntry>>(
  (ref) => ref.watch(referralRepositoryProvider).history(),
);
