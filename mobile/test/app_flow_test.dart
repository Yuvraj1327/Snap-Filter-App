import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/providers/providers.dart';
import 'package:snap_filter_app/features/auth/data/auth_repository.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';

import 'camera/camera_fakes.dart';

import 'support/fakes.dart';

void main() {
  late FakeAuthRepository auth;
  late FakeProfileRepository profiles;
  late FakeCameraService camera;

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(testConfig),
        localeStoreProvider.overrideWithValue(FakeLocaleStore()),
        authRepositoryProvider.overrideWithValue(auth),
        profileRepositoryProvider.overrideWithValue(profiles),
        cameraServiceProvider.overrideWithValue(camera),
        faceTrackerProvider.overrideWithValue(FakeFaceTracker()),
      ],
      child: const SnapFilterApp(),
    ));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> logIn(WidgetTester tester,
      {String email = 'asha@example.com', String password = 'GoodPass1'}) async {
    await tester.enterText(field('Email'), email);
    await tester.enterText(field('Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
  }

  setUp(() {
    auth = FakeAuthRepository();
    profiles = FakeProfileRepository();
    camera = FakeCameraService();
  });

  testWidgets('cold start without a session lands on the login screen', (tester) async {
    await pumpApp(tester);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('cold start with a stored session goes straight to home (persistence)', (tester) async {
    auth.hasSession = true;
    await pumpApp(tester);
    expect(find.byKey(const Key('home-screen')), findsOneWidget);
    expect(find.text('Welcome back'), findsNothing);
  });

  testWidgets('login form validates before calling Supabase', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(auth.calls, isEmpty);
  });

  testWidgets('successful login shows the home screen', (tester) async {
    await pumpApp(tester);
    await logIn(tester);
    expect(find.byKey(const Key('home-screen')), findsOneWidget);
  });

  testWidgets('invalid credentials show an error and stay on login', (tester) async {
    auth.signInError = const AppException(
        code: 'invalid_credentials', message: 'Incorrect email or password.');
    await pumpApp(tester);
    await logIn(tester, password: 'WrongPass1');
    expect(find.text('Incorrect email or password.'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('unverified email on login offers to resend the verification email', (tester) async {
    auth.signInError = const AppException(
        code: 'email_not_confirmed', message: 'Your email is not verified yet.');
    await pumpApp(tester);
    await logIn(tester);
    expect(find.textContaining('email is not verified yet'), findsOneWidget);
    await tester.tap(find.text('Resend verification email'));
    await tester.pumpAndSettle();
    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.textContaining('asha@example.com'), findsOneWidget);
  });

  testWidgets('network failure on login is reported clearly', (tester) async {
    auth.signInError = const AppException.network();
    await pumpApp(tester);
    await logIn(tester);
    expect(find.textContaining('Unable to reach the server'), findsOneWidget);
  });

  testWidgets('sign-up validates password rules and confirmation', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Sign up'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Full name'), 'New User');
    await tester.enterText(field('Email'), 'new@example.com');
    await tester.enterText(field('Password'), 'weak');
    await tester.enterText(field('Confirm password'), 'different');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign up'));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(auth.calls, isEmpty);
  });

  testWidgets('sign-up with email verification ends on clear instructions', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Sign up'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Full name'), 'New User');
    await tester.enterText(field('Email'), 'new@example.com');
    await tester.enterText(field('Password'), 'GoodPass1');
    await tester.enterText(field('Confirm password'), 'GoodPass1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign up'));
    await tester.pumpAndSettle();

    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.textContaining('new@example.com'), findsOneWidget);
    expect(auth.calls, contains('signUp:new@example.com:New User'));

    // Resend, then go back to login.
    await tester.tap(find.text('Resend verification email'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(auth.calls, contains('resend:new@example.com'));
    expect(find.textContaining('Resend email ('), findsOneWidget); // cooldown active

    await tester.tap(find.text('I have verified, log in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    // Let the cooldown timer finish so no timer is left pending.
    await tester.pump(const Duration(seconds: 61));
  });

  testWidgets('sign-up with an existing email shows the error', (tester) async {
    auth.signUpError = const AppException(
        code: 'user_already_exists', message: 'An account with this email already exists.');
    await pumpApp(tester);
    await tester.tap(find.text('Sign up'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Full name'), 'New User');
    await tester.enterText(field('Email'), 'new@example.com');
    await tester.enterText(field('Password'), 'GoodPass1');
    await tester.enterText(field('Confirm password'), 'GoodPass1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign up'));
    await tester.pumpAndSettle();
    expect(find.textContaining('account with this email already exists'), findsOneWidget);
  });

  testWidgets('API unreachable on start offers retry and log out', (tester) async {
    auth.hasSession = true;
    profiles.fetchError = const AppException.network();
    await pumpApp(tester);
    expect(find.textContaining('Unable to reach the server'), findsOneWidget);

    profiles.fetchError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-screen')), findsOneWidget);
  });

  testWidgets('profile screen shows details and saves edits through the API', (tester) async {
    auth.hasSession = true;
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Asha Rao'), findsWidgets);
    expect(find.text('asha@example.com'), findsWidgets); // header and the details card
    expect(find.text('ABCD1234'), findsOneWidget);

    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Full name'), '  ');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your name.'), findsOneWidget);
    expect(profiles.detailSaves, isEmpty);

    await tester.enterText(field('Full name'), 'Asha K Rao');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(profiles.detailSaves.single['full_name'], 'Asha K Rao');
    expect(find.text('Asha K Rao'), findsWidgets);
  });

  testWidgets('profile update failure is shown and the form stays open', (tester) async {
    auth.hasSession = true;
    profiles.updateError = const AppException(
        code: 'validation_error', message: 'Name is invalid.', statusCode: 422);
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Full name'), 'Someone');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Name is invalid.'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget); // still on the edit screen
  });

  testWidgets('settings lists all entries and logout returns to login', (tester) async {
    auth.hasSession = true;
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pumpAndSettle();
    expect(find.text('asha@example.com'), findsOneWidget);
    for (final label in [
      'Account security',
      'Appearance',
      'Language',
      'Notifications',
      'Subscription',
      'Refer & invite',
      'Privacy & account',
      'Help & Support',
      'About the app',
    ]) {
      await tester.scrollUntilVisible(find.text(label), 200);
      expect(find.text(label), findsOneWidget, reason: label);
    }

    // Help & Support is a real screen now (no contact details are configured in tests).
    await tester.ensureVisible(find.text('Help & Support'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Help & Support'));
    await tester.pumpAndSettle();
    expect(find.text('Contact details have not been provided yet.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Log out'));
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(auth.hasSession, isFalse);
    expect(auth.calls, contains('signOut'));
  });

  testWidgets('cancelling the logout dialog keeps the session', (tester) async {
    auth.hasSession = true;
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Log out'), 300);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(auth.hasSession, isTrue);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Settings')), findsOneWidget);
  });

  testWidgets('an expired session while using the app returns to login with a notice', (tester) async {
    auth.hasSession = true;
    await pumpApp(tester);
    expect(find.byKey(const Key('home-screen')), findsOneWidget);

    auth.emit(AuthSessionEvent.signedOut);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.textContaining('session has expired'), findsOneWidget);
  });

  testWidgets('home opens the camera, and closing it returns to home with the session intact', (tester) async {
    auth.hasSession = true;
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('home-camera')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('fake-preview')), findsOneWidget);

    await tester.tap(find.byTooltip('Close camera'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-screen')), findsOneWidget);
    expect(camera.liveCameras, 0, reason: 'camera released on leaving the screen');
    expect(auth.hasSession, isTrue);
  });

  testWidgets('the camera route is protected: signed-out users cannot reach it', (tester) async {
    await pumpApp(tester);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(camera.openedFacings, isEmpty);
  });
}
