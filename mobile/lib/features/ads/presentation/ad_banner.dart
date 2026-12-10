import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/ad_controller.dart';
import '../data/ad_service.dart';

/// A banner ad. Takes no space until an ad has loaded and shows nothing if it fails,
/// so a missing ad never leaves a gap or an error. The native ad is disposed with the widget.
class AdBanner extends ConsumerStatefulWidget {
  const AdBanner({super.key});

  @override
  ConsumerState<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends ConsumerState<AdBanner> {
  BannerHandle? _banner;
  bool _requested = false;
  bool _disposed = false;

  Future<void> _load(int width) async {
    _requested = true;
    final handle = await ref.read(adServiceProvider).loadBanner(width);
    if (_disposed || !mounted) {
      handle?.dispose();
      return;
    }
    setState(() => _banner = handle);
  }

  @override
  void dispose() {
    _disposed = true;
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(adControllerProvider.select((s) => s.enabled));
    if (!enabled) return const SizedBox.shrink();
    final banner = _banner;
    if (banner == null) {
      if (!_requested) {
        final width = MediaQuery.sizeOf(context).width.truncate();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_requested) _load(width);
        });
      }
      return const SizedBox.shrink();
    }
    return SafeArea(
      top: false,
      child: SizedBox(
        key: const Key('ad-banner'),
        width: double.infinity,
        height: banner.height,
        child: banner.widget,
      ),
    );
  }
}
