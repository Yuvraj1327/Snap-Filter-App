// QA-ONLY entry point (never part of the shipped app: `flutter run/build -t tool/qa/qa_camera_main.dart`).
//
// Opens the REAL camera screen (real custom 3D engine, real MediaPipe tracking, real Filament renderer, real capture) without
// the sign-in wall, so the filters can be tested on an emulator / device without an account on the production backend. It does
// not touch authentication: no session exists, so any call that needs one (the remote filter list, model downloads) fails
// exactly as it would for a signed-out user, and only the bundled 3D looks are available.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/config/env_file.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/auth/data/supabase_auth_repository.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';
import 'package:snap_filter_app/l10n/generated/app_localizations.dart';
import 'package:snap_filter_app/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = AppConfig.fromEnvironment(fallback: await loadDevEnvFile());
  await Supabase.initialize(url: config.supabaseUrl, publishableKey: config.supabaseAnonKey);
  await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        // The real repository (never signs in): the 3D library reads the session through it.
        authRepositoryProvider.overrideWithValue(
          SupabaseAuthRepository(Supabase.instance.client.auth, emailRedirectUrl: config.authRedirectUrl),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const CameraScreen(),
      ),
    ),
  );
}
