import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_session_services.dart';
import 'core/connectivity/presentation/connectivity_gate.dart';
import 'core/l10n/l10n.dart';
import 'features/localization/application/locale_controller.dart';
import 'features/settings/application/theme_controller.dart';
import 'constants/app_constants.dart';
import 'routing/app_router.dart';
import 'theme/app_theme.dart';

/// Root widget. Dependencies (config, Supabase auth repository) are supplied by
/// the enclosing [ProviderScope] (see `main.dart`).
class SnapFilterApp extends ConsumerWidget {
  const SnapFilterApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeControllerProvider),
      locale: ref.watch(localeControllerProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // New Looks only works online: the gate lays the No Internet screen over everything (the app below is kept as it is).
      builder: (context, child) => ConnectivityGate(child: AppSessionServices(child: child ?? const SizedBox.shrink())),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
