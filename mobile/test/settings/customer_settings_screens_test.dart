import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/app.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/services/link_launcher.dart';
import 'package:snap_filter_app/features/ads/application/ad_controller.dart';
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';
import 'package:snap_filter_app/features/localization/application/locale_controller.dart';
import 'package:snap_filter_app/features/notifications/application/push_controller.dart';
import 'package:snap_filter_app/features/profile/application/profile_providers.dart';
import 'package:snap_filter_app/features/profile/data/profile_photo_picker.dart';
import 'package:snap_filter_app/features/settings/application/theme_controller.dart';
import 'package:snap_filter_app/features/settings/data/theme_store.dart';
import 'package:snap_filter_app/models/user_profile.dart';

import '../camera/camera_fakes.dart';
import '../support/fakes.dart';
import '../support/step7_fakes.dart';

class FakePhotoPicker implements ProfilePhotoPicker {
  Uint8List? result = Uint8List.fromList([1, 2, 3]);
  Object? error;
  final sources = <ProfilePhotoSource>[];

  @override
  Future<Uint8List?> pick(ProfilePhotoSource source) async {
    sources.add(source);
    if (error != null) throw error!;
    return result;
  }
}

Map<String, dynamic> _page(List<Map<String, dynamic>> items) =>
    {'items': items, 'total': items.length, 'page': 1, 'page_size': 100};

void main() {
  late ApiHarness api;
  late FakeProfileRepository profiles;
  late FakePhotoPicker picker;
  late FakeAdService ads;
  late FakePushService push;
  late InMemoryThemeStore themeStore;
  late Map<String, Object> savedPrefs;
  late List<Map<String, dynamic>> prefPatches;

  setUp(() {
    api = ApiHarness();
    profiles = FakeProfileRepository();
    picker = FakePhotoPicker();
    ads = FakeAdService();
    push = FakePushService();
    themeStore = InMemoryThemeStore();
    savedPrefs = {'theme': 'system', 'push_enabled': true};
    prefPatches = [];
    api.routes({
      'GET /users/me/preferences': (_) => jsonResponse(200, savedPrefs),
      'PATCH /users/me/preferences': (o) {
        final body = Map<String, dynamic>.from(o.data as Map);
        prefPatches.add(body);
        savedPrefs = {...savedPrefs, ...body};
        return jsonResponse(200, savedPrefs);
      },
      'GET /subscriptions/me/status': (_) => jsonResponse(200, {'is_subscribed': false, 'subscription': null}),
      'GET /subscriptions/me': (_) => jsonResponse(200, _page(const [])),
      'GET /subscription-plans': (_) => jsonResponse(200, _page(const [])),
      'GET /referrals/me': (_) =>
          jsonResponse(200, {'referral_code': 'ABCD1234', 'total_referred': 0, 'was_referred': false}),
      'GET /referrals/me/history': (_) => jsonResponse(200, _page(const [])),
      'GET /notifications': (_) => jsonResponse(200, {..._page(const []), 'unread_count': 0}),
      'GET /categories': (_) => jsonResponse(200, _page(const [])),
      'GET /filters': (_) => jsonResponse(200, _page(const [])),
    });
  });

  Future<void> pumpApp(WidgetTester tester, {ThemeStore? store}) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...signedInOverrides(api, profiles: profiles),
        localeStoreProvider.overrideWithValue(FakeLocaleStore()),
        themeStoreProvider.overrideWithValue(store ?? themeStore),
        profilePhotoPickerProvider.overrideWithValue(picker),
        pushServiceProvider.overrideWithValue(push),
        adServiceProvider.overrideWithValue(ads),
        linkLauncherProvider.overrideWithValue(FakeLinkLauncher()),
        cameraServiceProvider.overrideWithValue(FakeCameraService()),
        faceTrackerProvider.overrideWithValue(FakeFaceTracker()),
      ],
      child: const SnapFilterApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openSettingsEntry(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pumpAndSettle();
    // The list is lazy: build the row first (the page grows when a section gets taller).
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(Key(key)), 200, scrollable: list);
    // A row built in the list's cache area is "found" but can still be below the visible part: scroll until it is really on screen.
    for (var i = 0; i < 20 && tester.getRect(find.byKey(Key(key))).bottom > tester.getRect(list).bottom; i++) {
      await tester.drag(list, const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  ThemeMode appThemeMode(WidgetTester tester) => tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;

  Future<void> tapScrolled(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first); // the list is lazy: build the row first
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  // ------------------------------------------------------------------ appearance
  group('Appearance', () {
    testWidgets('is Light by default; Dark and Light apply at once and are saved', (tester) async {
      await pumpApp(tester);
      expect(appThemeMode(tester), ThemeMode.light);

      await openSettingsEntry(tester, 'settings-appearance');
      expect(find.text('System default'), findsOneWidget);
      await tester.tap(find.byKey(const Key('theme-dark')));
      await tester.pumpAndSettle();
      expect(appThemeMode(tester), ThemeMode.dark);
      expect(themeStore.read(), ThemeMode.dark);
      expect(prefPatches.last, {'theme': 'dark'});

      await tester.tap(find.byKey(const Key('theme-light')));
      await tester.pumpAndSettle();
      expect(appThemeMode(tester), ThemeMode.light);
      expect(prefPatches.last, {'theme': 'light'});

      await tester.tap(find.byKey(const Key('theme-system')));
      await tester.pumpAndSettle();
      expect(appThemeMode(tester), ThemeMode.system);
    });

    testWidgets('the Settings list shows the current appearance', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-appearance');
      await tester.tap(find.byKey(const Key('theme-dark')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('settings-appearance')), matching: find.text('Dark')), findsOneWidget);
    });

    testWidgets('a saved choice is used when the app starts again', (tester) async {
      await pumpApp(tester, store: InMemoryThemeStore(ThemeMode.dark));
      expect(appThemeMode(tester), ThemeMode.dark);
    });

    testWidgets('an account that cannot be reached still changes the device, and says so', (tester) async {
      await pumpApp(tester);
      api.routes({'PATCH /users/me/preferences': (_) => jsonResponse(500, errorBody('server_error', 'Boom'))});
      await openSettingsEntry(tester, 'settings-appearance');
      await tester.tap(find.byKey(const Key('theme-dark')));
      await tester.pumpAndSettle();
      expect(appThemeMode(tester), ThemeMode.dark);
      expect(find.textContaining('could not be saved to your account'), findsOneWidget);
    });

    testWidgets('the account theme is adopted on a device that never chose one', (tester) async {
      savedPrefs = {'theme': 'dark', 'push_enabled': true};
      await pumpApp(tester);
      expect(appThemeMode(tester), ThemeMode.dark);
      expect(themeStore.read(), isNull);
    });
  });

  // ------------------------------------------------------------------ notification settings
  group('Notification settings', () {
    testWidgets('shows the saved preference and this device status', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-notifications');
      expect(find.text('Notification settings'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('push-preference'))).value, isTrue);
      expect(find.byKey(const Key('push-off-hint')), findsNothing);
      expect(find.byKey(const Key('push-status-off')), findsOneWidget);
    });

    testWidgets('turning push off is saved to the account and explains the inbox still works', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-notifications');
      await tester.tap(find.byKey(const Key('push-preference')));
      await tester.pumpAndSettle();
      expect(prefPatches.last, {'push_enabled': false});
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('push-preference'))).value, isFalse);
      expect(find.byKey(const Key('push-off-hint')), findsOneWidget);
    });

    testWidgets('the saved preference is shown again on the next visit (persisted)', (tester) async {
      savedPrefs = {'theme': 'system', 'push_enabled': false};
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-notifications');
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('push-preference'))).value, isFalse);
    });

    testWidgets('a failed save puts the switch back and says why', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-notifications');
      api.routes({
        'GET /users/me/preferences': (_) => jsonResponse(200, savedPrefs),
        'PATCH /users/me/preferences': (_) => jsonResponse(500, errorBody('server_error', 'Could not save')),
      });
      await tester.tap(find.byKey(const Key('push-preference')));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('push-preference'))).value, isTrue);
      expect(find.text('Could not save'), findsOneWidget);
    });

    testWidgets('a load failure offers a retry; the inbox stays reachable', (tester) async {
      await pumpApp(tester);
      api.routes({'GET /users/me/preferences': (_) => jsonResponse(500, errorBody('server_error', 'Down'))});
      await openSettingsEntry(tester, 'settings-notifications');
      expect(find.text('Down'), findsOneWidget);
      api.routes({
        'GET /users/me/preferences': (_) => jsonResponse(200, savedPrefs),
        'GET /notifications': (_) => jsonResponse(200, {..._page(const []), 'unread_count': 0}),
      });
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('push-preference')), findsOneWidget);
      await tester.tap(find.byKey(const Key('open-inbox')));
      await tester.pumpAndSettle();
      expect(find.text('No notifications yet.'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------ account security
  group('Account security', () {
    testWidgets('lists change password and change email (showing the current email)', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-security');
      expect(find.byKey(const Key('security-password')), findsOneWidget);
      expect(find.text('Your current email: asha@example.com'), findsOneWidget);
    });

    testWidgets('change password validates, then verifies the current password and changes it', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-security');
      await tester.tap(find.byKey(const Key('security-password')));
      await tester.pumpAndSettle();

      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Update password'));
      expect(find.text('Enter your password.'), findsOneWidget);
      expect(api.auth.calls.where((c) => c.startsWith('changePassword')), isEmpty);

      await tester.enterText(field('Current password'), 'Correct-Horse-1');
      await tester.enterText(field('New password'), 'short');
      await tester.enterText(field('Confirm new password'), 'short');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Update password'));
      expect(find.text('Use at least 8 characters.'), findsOneWidget);

      await tester.enterText(field('New password'), 'Brand-New-Pass-2');
      await tester.enterText(field('Confirm new password'), 'Different-Pass-3');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Update password'));
      expect(find.text('Passwords do not match.'), findsOneWidget);

      await tester.enterText(field('Confirm new password'), 'Brand-New-Pass-2');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Update password'));
      expect(api.auth.calls, containsAllInOrder(['verifyPassword:asha@example.com', 'changePassword:Correct-Horse-1>Brand-New-Pass-2']));
      expect(find.text('Your password was changed.'), findsOneWidget);
      expect(find.text('Account security'), findsOneWidget, reason: 'returned to the previous screen');
    });

    testWidgets('a wrong current password changes nothing and says so', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-security');
      await tester.tap(find.byKey(const Key('security-password')));
      await tester.pumpAndSettle();
      await tester.enterText(field('Current password'), 'not-my-password');
      await tester.enterText(field('New password'), 'Brand-New-Pass-2');
      await tester.enterText(field('Confirm new password'), 'Brand-New-Pass-2');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Update password'));
      expect(find.text('The current password is not correct.'), findsOneWidget);
      expect(api.auth.calls.where((c) => c.startsWith('changePassword')), isEmpty);
    });

    testWidgets('a rejected new password (same as before) is explained', (tester) async {
      api.auth.changePasswordError =
          const AppException(code: 'same_password', message: 'same');
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-security');
      await tester.tap(find.byKey(const Key('security-password')));
      await tester.pumpAndSettle();
      await tester.enterText(field('Current password'), 'Correct-Horse-1');
      await tester.enterText(field('New password'), 'Correct-Horse-1');
      await tester.enterText(field('Confirm new password'), 'Correct-Horse-1');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Update password'));
      expect(find.text('Choose a password different from your current one.'), findsOneWidget);
    });

    testWidgets('change email: refuses the current address, checks the password, then asks Supabase for a confirmation link', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-security');
      await tester.tap(find.byKey(const Key('security-email')));
      await tester.pumpAndSettle();

      await tester.enterText(field('New email address'), 'ASHA@example.com');
      await tester.enterText(field('Password'), 'Correct-Horse-1');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Send confirmation link'));
      expect(find.text('That is already your email address.'), findsOneWidget);
      expect(api.auth.calls.where((c) => c.startsWith('changeEmail')), isEmpty);

      await tester.enterText(field('New email address'), 'asha.new@example.com');
      await tester.enterText(field('Password'), 'wrong');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Send confirmation link'));
      expect(find.text('The current password is not correct.'), findsOneWidget);
      expect(api.auth.calls.where((c) => c.startsWith('changeEmail')), isEmpty);

      await tester.enterText(field('Password'), 'Correct-Horse-1');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Send confirmation link'));
      expect(api.auth.calls, contains('changeEmail:asha.new@example.com'));
      expect(find.byKey(const Key('email-change-sent')), findsOneWidget);
      expect(find.textContaining('asha.new@example.com'), findsWidgets);
      // The address on the account does not change until the link is opened.
      expect(find.text('Your current email: asha@example.com'), findsNothing);
    });
  });

  // ------------------------------------------------------------------ profile
  group('My profile', () {
    Future<void> openEdit(WidgetTester tester) async {
      await openSettingsEntry(tester, 'settings-profile');
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows email, phone and date of birth (or "Not set")', (tester) async {
      profiles.profile = FakeProfileRepository(
              profile: UserProfileFixture.with_(phone: '+91 98765 43210', dob: '1995-04-20'))
          .profile;
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-profile');
      expect(find.text('+91 98765 43210'), findsOneWidget);
      expect(find.textContaining('1995'), findsOneWidget);
      expect(find.byKey(const Key('profile-change-email')), findsOneWidget);
    });

    testWidgets('saves the name and optional details; invalid phone is refused', (tester) async {
      await pumpApp(tester);
      await openEdit(tester);

      await tester.enterText(field('Phone number'), 'call me');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(find.text('Enter a valid phone number.'), findsOneWidget);
      expect(profiles.detailSaves, isEmpty);

      await tester.enterText(field('Phone number'), '+91 98765 43210');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(profiles.detailSaves.single, {'full_name': 'Asha Rao', 'phone': '+91 98765 43210', 'dob': null});
      expect(find.text('Profile updated.'), findsOneWidget);
      expect(find.text('+91 98765 43210'), findsOneWidget);
    });

    testWidgets('a saved phone number can be cleared again', (tester) async {
      profiles.profile = UserProfileFixture.with_(phone: '+91 98765 43210');
      await pumpApp(tester);
      await openEdit(tester);
      await tester.enterText(field('Phone number'), '');
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(profiles.detailSaves.single['phone'], isNull);
    });

    testWidgets('date of birth can be picked and cleared', (tester) async {
      await pumpApp(tester);
      await openEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('profile-dob-field')));
      await tester.tap(find.byKey(const Key('profile-dob-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile-dob-clear')), findsOneWidget);
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(profiles.detailSaves.single['dob'], isA<DateTime>());

      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile-dob-clear')));
      await tester.tap(find.byKey(const Key('profile-dob-clear')));
      await tester.pumpAndSettle();
      await tapScrolled(tester, find.widgetWithText(FilledButton, 'Save changes'));
      expect(profiles.detailSaves.last['dob'], isNull);
    });

    testWidgets('profile photo: add from the gallery, then change it with the camera', (tester) async {
      await pumpApp(tester);
      await openEdit(tester);
      expect(find.text('Add photo'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-change')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo-remove')), findsNothing, reason: 'nothing to remove yet');
      await tester.tap(find.byKey(const Key('photo-gallery')));
      await tester.pumpAndSettle();
      expect(picker.sources, [ProfilePhotoSource.gallery]);
      expect(profiles.uploadedPhotos.single, [1, 2, 3]);
      expect(find.text('Profile photo updated.'), findsOneWidget);
      expect(find.text('Change photo'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-camera')));
      await tester.pumpAndSettle();
      expect(picker.sources.last, ProfilePhotoSource.camera);
      expect(profiles.uploadedPhotos.length, 2);
    });

    testWidgets('profile photo: dismissing the picker uploads nothing', (tester) async {
      picker.result = null;
      await pumpApp(tester);
      await openEdit(tester);
      await tester.tap(find.byKey(const Key('photo-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-gallery')));
      await tester.pumpAndSettle();
      expect(profiles.uploadedPhotos, isEmpty);
      expect(find.byKey(const Key('photo-error')), findsNothing);
    });

    testWidgets('profile photo: denied access and upload failures are explained', (tester) async {
      picker.error = const PhotoFailure(PhotoFailureKind.permissionDenied, 'denied');
      await pumpApp(tester);
      await openEdit(tester);
      await tester.tap(find.byKey(const Key('photo-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-camera')));
      await tester.pumpAndSettle();
      expect(find.text('Allow camera or photo access in Settings to choose a picture.'), findsOneWidget);

      picker.error = null;
      profiles.photoError = const AppException(code: 'upload_failed', message: 'x', statusCode: 400);
      await tester.tap(find.byKey(const Key('photo-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-gallery')));
      await tester.pumpAndSettle();
      expect(find.text('The photo could not be uploaded. Please try again.'), findsOneWidget);
    });

    testWidgets('profile photo: remove asks first, then removes it', (tester) async {
      profiles.profile = UserProfileFixture.with_(photoUrl: 'https://photos.test/me.jpg');
      await pumpApp(tester);
      await openEdit(tester);
      expect(find.text('Change photo'), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-remove')));
      await tester.pumpAndSettle();
      expect(find.text('Remove your profile photo?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(profiles.photoRemovals, 0);

      await tester.tap(find.byKey(const Key('photo-change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-remove-confirm')));
      await tester.pumpAndSettle();
      expect(profiles.photoRemovals, 1);
      expect(find.text('Profile photo removed.'), findsOneWidget);
      expect(find.text('Add photo'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------ privacy & delete account
  group('Privacy and account deletion', () {
    testWidgets('privacy explains what is stored, links the policy, hides ad choices unless required', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-privacy');
      expect(find.byKey(const Key('privacy-data-body')), findsOneWidget);
      expect(find.byKey(const Key('privacy-ad-choices')), findsNothing);
      await tester.tap(find.byKey(const Key('privacy-policy')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Privacy Policy')), findsOneWidget);
    });

    testWidgets('ad privacy choices appear where required and open the consent form', (tester) async {
      ads.privacyOptions = true;
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-privacy');
      await tester.tap(find.byKey(const Key('privacy-ad-choices')));
      await tester.pumpAndSettle();
      expect(ads.privacyOptionsShown, 1);
    });

    Future<void> openDelete(WidgetTester tester) async {
      await openSettingsEntry(tester, 'settings-privacy');
      await tester.tap(find.byKey(const Key('privacy-delete-account')));
      await tester.pumpAndSettle();
    }

    testWidgets('the delete button stays off until the user confirms they understand', (tester) async {
      await pumpApp(tester);
      await openDelete(tester);
      FilledButton button() => tester.widget<FilledButton>(find.byKey(const Key('delete-account-button')));
      expect(button().onPressed, isNull);
      await tapScrolled(tester, find.byKey(const Key('delete-understand')));
      expect(button().onPressed, isNotNull);
    });

    testWidgets('a password is required, and a final confirmation can still cancel', (tester) async {
      await pumpApp(tester);
      await openDelete(tester);
      await tapScrolled(tester, find.byKey(const Key('delete-understand')));
      await tapScrolled(tester, find.byKey(const Key('delete-account-button')));
      expect(find.text('Enter your password.'), findsOneWidget);
      expect(profiles.deletions, isEmpty);

      await tester.enterText(field('Password'), 'Correct-Horse-1');
      await tapScrolled(tester, find.byKey(const Key('delete-account-button')));
      expect(find.text('Delete your account?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete-cancel')));
      await tester.pumpAndSettle();
      expect(profiles.deletions, isEmpty);
    });

    testWidgets('deleting the account ends the session and returns to login with a notice', (tester) async {
      await pumpApp(tester);
      await openDelete(tester);
      await tester.enterText(field('Password'), 'Correct-Horse-1');
      await tapScrolled(tester, find.byKey(const Key('delete-understand')));
      await tapScrolled(tester, find.byKey(const Key('delete-account-button')));
      await tester.tap(find.byKey(const Key('delete-confirm')));
      await tester.pumpAndSettle();

      expect(profiles.deletions, ['Correct-Horse-1']);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Your account has been deleted.'), findsOneWidget);
      expect(api.auth.hasSession, isFalse);
    });

    testWidgets('a wrong password keeps the account and the session', (tester) async {
      profiles.deleteError =
          const AppException(code: 'invalid_password', message: 'The password is incorrect.', statusCode: 403);
      await pumpApp(tester);
      await openDelete(tester);
      await tester.enterText(field('Password'), 'nope');
      await tapScrolled(tester, find.byKey(const Key('delete-understand')));
      await tapScrolled(tester, find.byKey(const Key('delete-account-button')));
      await tester.tap(find.byKey(const Key('delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('That password is not correct.'), findsOneWidget);
      expect(api.auth.hasSession, isTrue);
      expect(find.text('Delete account'), findsWidgets, reason: 'still on the delete screen');
    });

    testWidgets('an administrator is told why the account cannot be deleted here', (tester) async {
      profiles.deleteError = const AppException(
          code: 'admin_account_cannot_be_deleted', message: 'x', statusCode: 409);
      await pumpApp(tester);
      await openDelete(tester);
      await tester.enterText(field('Password'), 'Correct-Horse-1');
      await tapScrolled(tester, find.byKey(const Key('delete-understand')));
      await tapScrolled(tester, find.byKey(const Key('delete-account-button')));
      await tester.tap(find.byKey(const Key('delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Administrator accounts cannot be deleted here'), findsOneWidget);
    });

    testWidgets('an active subscription triggers a warning that billing is not cancelled', (tester) async {
      api.routes({
        'GET /subscriptions/me/status': (_) => jsonResponse(200, {
              'is_subscribed': true,
              'subscription': {
                'id': 's1',
                'plan_id': 'p1',
                'plan_name': 'Monthly',
                'status': 'active',
                'starts_at': '2026-12-01T00:00:00Z',
                'expires_at': '2027-01-01T00:00:00Z',
                'platform': 'android',
                'source': 'store',
              },
            }),
        'GET /users/me/preferences': (_) => jsonResponse(200, savedPrefs),
      });
      await pumpApp(tester);
      await openDelete(tester);
      expect(find.byKey(const Key('delete-subscription-warning')), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------ About
  group('About the app', () {
    testWidgets('shows terms and privacy policy entries that open the legal screens', (tester) async {
      await pumpApp(tester);
      await openSettingsEntry(tester, 'settings-about');
      await tester.tap(find.byKey(const Key('about-terms')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Terms & Conditions')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('about-privacy')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Privacy Policy')), findsOneWidget);
    });
  });

  testWidgets('log out is still available and secure (session ended, back at login)', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('nav-settings')));
    await tester.pumpAndSettle();
    await tapScrolled(tester, find.byKey(const Key('settings-logout')));
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(api.auth.hasSession, isFalse);
  });
}

/// Builds profiles with the optional fields filled in.
abstract final class UserProfileFixture {
  static UserProfile with_({String? phone, String? dob, String? photoUrl}) =>
      UserProfile.fromJson(profileJson(phone: phone, dateOfBirth: dob, photoUrl: photoUrl));
}
