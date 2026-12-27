import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connectivity_controller.dart';
import 'no_internet_screen.dart';

/// Puts the No Internet screen over the whole app while New Looks cannot be reached, and takes it away by itself when the
/// connection is back.
///
/// The app underneath is NEVER rebuilt or re-created for this: the router, the signed-in session, an open camera and a loaded
/// filter all stay exactly as they were (the screen is a layer on top, not a route), so a dropped connection cannot lose the
/// session or make the camera initialise again. While the layer is up the app below is hidden from touch and screen readers.
class ConnectivityGate extends ConsumerStatefulWidget {
  const ConnectivityGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ConnectivityGate> createState() => _ConnectivityGateState();
}

class _ConnectivityGateState extends ConsumerState<ConnectivityGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.read(connectivityControllerProvider.notifier).onResumed();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(connectivityControllerProvider);
    final blocked = state.isOffline;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(excluding: blocked, child: widget.child),
        if (blocked)
          Positioned.fill(
            child: NoInternetScreen(
              state: state,
              onRetry: () => ref.read(connectivityControllerProvider.notifier).retry(),
            ),
          ),
      ],
    );
  }
}
