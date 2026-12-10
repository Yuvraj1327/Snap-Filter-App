import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the system share sheet (every sharing app the device offers).
abstract interface class ShareService {
  Future<void> shareText(String text, {String? subject});
}

class SharePlusShareService implements ShareService {
  const SharePlusShareService();

  @override
  Future<void> shareText(String text, {String? subject}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  }
}

final shareServiceProvider = Provider<ShareService>((ref) => const SharePlusShareService());
