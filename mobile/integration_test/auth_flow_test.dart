// On-device end-to-end test: real app UI on an Android/iOS device or emulator,
// talking to a stand-in Supabase Auth server and the real FastAPI backend.
// Run through `test/integration/run_on_device.py` (it supplies the dart-defines).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:snap_filter_app/main.dart' as app;

const _authBase = String.fromEnvironment('SUPABASE_URL');

Future<void> _hook(String path) async {
  final c = HttpClient();
  final r = await (await c.getUrl(Uri.parse('$_authBase$path'))).close();
  await r.drain<void>();
  c.close();
}

Future<void> _pumpUntil(WidgetTester t, Finder f, {int seconds = 20}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
    if (f.evaluate().isNotEmpty) {
      await t.pumpAndSettle();
      return;
    }
  }
  fail('Timed out waiting for $f');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('signup -> verify email -> login -> profile -> logout -> login', (t) async {
    final email = 'device${DateTime.now().millisecondsSinceEpoch}@example.test';
    Finder field(String label) => find.widgetWithText(TextFormField, label);

    await app.main();
    await _pumpUntil(t, find.text('Welcome back'));

    // Invalid credentials.
    await t.enterText(field('Email'), email);
    await t.enterText(field('Password'), 'GoodPass1');
    await t.tap(find.widgetWithText(FilledButton, 'Log in'));
    await _pumpUntil(t, find.text('Incorrect email or password.'));

    // Sign up -> email verification required.
    await t.tap(find.text('Sign up'));
    await t.pumpAndSettle();
    await t.enterText(field('Full name'), 'Device Tester');
    await t.enterText(field('Email'), email);
    await t.enterText(field('Password'), 'GoodPass1');
    await t.enterText(field('Confirm password'), 'GoodPass1');
    await t.tap(find.widgetWithText(FilledButton, 'Sign up'));
    await _pumpUntil(t, find.text('Verify your email'));

    // Logging in before verifying is refused with clear guidance.
    await t.tap(find.text('I have verified, log in'));
    await t.pumpAndSettle();
    await t.enterText(field('Email'), email);
    await t.enterText(field('Password'), 'GoodPass1');
    await t.tap(find.widgetWithText(FilledButton, 'Log in'));
    await _pumpUntil(t, find.textContaining('not verified'));

    // Verify (out of band, like clicking the emailed link), then log in.
    await _hook('/_confirm?email=${Uri.encodeQueryComponent(email)}');
    await t.tap(find.widgetWithText(FilledButton, 'Log in'));
    await _pumpUntil(t, find.text('Hi, Device Tester!')); // profile came from FastAPI

    // Profile screen + edit through FastAPI.
    await t.tap(find.byTooltip('Profile'));
    await t.pumpAndSettle();
    expect(find.text(email), findsOneWidget);
    await t.tap(find.text('Edit profile'));
    await t.pumpAndSettle();
    await t.enterText(field('Full name'), 'Renamed Tester');
    await t.tap(find.text('Save changes'));
    await _pumpUntil(t, find.text('Renamed Tester'));

    // Settings -> logout -> login screen.
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Log out'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Log out'));
    await _pumpUntil(t, find.text('Welcome back'));

    // Log back in: the renamed profile persisted in the backend database.
    await t.enterText(field('Email'), email);
    await t.enterText(field('Password'), 'GoodPass1');
    await t.tap(find.widgetWithText(FilledButton, 'Log in'));
    await _pumpUntil(t, find.text('Hi, Renamed Tester!'));

    // The session is left signed in on purpose: run_on_device.py then restarts the
    // app to verify the session persists.
  });
}
