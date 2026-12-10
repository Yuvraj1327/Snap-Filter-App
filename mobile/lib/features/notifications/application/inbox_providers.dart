import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/notification_models.dart';
import 'push_controller.dart';

/// The notification inbox. Re-fetched each time the screen opens.
final inboxProvider = FutureProvider.autoDispose<InboxPage>(
  (ref) => ref.watch(notificationRepositoryProvider).inbox(),
);
