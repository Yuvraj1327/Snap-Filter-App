// On-device check of the permission-DENIED path with the real camera plugin.
// Driven by test/integration/run_camera_on_emulator.py, which taps "Don't allow"
// on the real system permission dialog.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/camera/presentation/camera_screen.dart';

const _config = AppConfig(
  environment: AppEnvironment.dev,
  apiBaseUrl: 'http://unused',
  supabaseUrl: '',
  supabaseAnonKey: '',
  supportEmail: '',
  websiteUrl: '',
  instagramUrl: '',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('real permission denial shows the permission-needed screen', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [appConfigProvider.overrideWithValue(_config)],
      child: const MaterialApp(home: CameraScreen()),
    ));
    for (var i = 0; i < 300; i++) {
      await t.pump(const Duration(milliseconds: 200));
      if (find.text('Camera access needed').evaluate().isNotEmpty) break;
    }
    expect(find.text('Camera access needed'), findsOneWidget);
    expect(find.text('Allow camera'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
    // ignore: avoid_print
    print('DEVICE_REPORT permission_denied_screen=ok');
  });
}
