// QA-ONLY entry point (never part of the shipped app): `flutter build apk -t tool/qa/qa_photo_main.dart`.
//
// Lists still images that were pushed to /storage/emulated/0/Android/data/com.newlooks.hairbeard/files (prefix `qa_`) and opens the REAL still-photo try-on screen (the same
// MediaPipe model, 3D renderer and Complete Look sheet as the gallery feature) on the chosen one. No camera and no real person
// is involved: the face comes from the test image. No sign-in is used, so only the bundled 3D looks are available.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/config/env_file.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/auth/data/supabase_auth_repository.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';
import 'package:snap_filter_app/features/gallery/presentation/photo_try_on_screen.dart';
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
        home: const _Picker(),
      ),
    ),
  );
}

class _Picker extends StatefulWidget {
  const _Picker();

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late Future<List<File>> _files = _load();

  Future<List<File>> _load() async {
    // The app creates its own external files folder, so adb (`push`) can drop test images into it and the app can read them.
    final dir = await getExternalStorageDirectory();
    if (dir == null) return [];
    return dir.listSync().whereType<File>().where((f) => f.path.split('/').last.startsWith('qa_')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('QA still photos'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => _files = _load()))],
      ),
      body: FutureBuilder<List<File>>(
        future: _files,
        builder: (context, snap) => ListView(
          children: [
            for (final f in snap.data ?? const <File>[])
              ListTile(
                leading: Image.file(f, width: 56, height: 56, fit: BoxFit.cover),
                title: Text(f.path.split('/').last),
                onTap: () async {
                  // The renderer only reads photos inside the app's own storage: copy the test image into the cache first.
                  final tmp = await getTemporaryDirectory();
                  final copy = await f.copy('${tmp.path}/${f.path.split('/').last}');
                  if (!context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PhotoTryOnScreen(photo: PickedPhoto(path: copy.path, format: ImageFormat.jpeg)),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
