import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../auth/application/auth_state.dart';
import 'widgets/home_nav_bar.dart';

/// The frame around every signed-in page: the page above, the bottom navigation bar below. Because
/// it wraps the pages (instead of being part of Home), the bar stays while the user opens Explore,
/// Gallery, Profile, Settings and the rest. The camera is outside it, full screen.
///
/// The bar hides while the keyboard is open (it would only steal room from the form) and while
/// signed out (the language screen is reachable from the login).
class AppShell extends ConsumerWidget {
  const AppShell({required this.location, required this.child, super.key});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(authControllerProvider.select((s) => s.status == AuthStatus.authenticated));
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      body: child,
      bottomNavigationBar: signedIn && !keyboardOpen ? HomeNavBar(location: location) : null,
    );
  }
}
