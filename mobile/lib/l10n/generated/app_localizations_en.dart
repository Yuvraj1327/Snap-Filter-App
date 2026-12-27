// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get commonTryAgain => 'Try again';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonCopy => 'Copy';

  @override
  String get commonOpenSettings => 'Open settings';

  @override
  String get commonLoading => 'Loading…';

  @override
  String get commonNotSet => 'Not set';

  @override
  String get commonComingSoon => 'Coming soon';

  @override
  String get errorNetwork =>
      'Unable to reach the server. Check your connection.';

  @override
  String get errorTimeout =>
      'The server took too long to respond. Please try again.';

  @override
  String get errorUnknown => 'Something went wrong. Please try again.';

  @override
  String get errorInvalidCredentials => 'Incorrect email or password.';

  @override
  String get errorEmailNotConfirmed =>
      'Your email is not verified yet. Check your inbox for the verification link.';

  @override
  String get errorUserExists =>
      'An account with this email already exists. Try logging in.';

  @override
  String get errorWeakPassword =>
      'That password is too weak. Use at least 8 characters with upper-case, lower-case and a number.';

  @override
  String get errorSignupDisabled => 'Sign-ups are currently disabled.';

  @override
  String get errorRateLimited =>
      'Too many attempts. Please wait a moment and try again.';

  @override
  String get errorInvalidInput => 'Please check the details you entered.';

  @override
  String get errorAuthFailed => 'Authentication failed. Please try again.';

  @override
  String get errorSessionExpired =>
      'Your session has expired. Please log in again.';

  @override
  String get errorAssetDownload => 'The filter file could not be downloaded.';

  @override
  String get errorInvalidReferral => 'This referral code is not valid.';

  @override
  String get errorSelfReferral => 'You cannot use your own referral code.';

  @override
  String get errorReferralUsed => 'You have already used a referral code.';

  @override
  String get errorPurchaseClaimed =>
      'This purchase is already linked to another account.';

  @override
  String get errorPurchaseOtherAccount =>
      'This purchase was made with a different account.';

  @override
  String get errorPurchaseInvalid =>
      'The store did not recognise this purchase.';

  @override
  String get errorPurchasePending => 'This purchase is still pending payment.';

  @override
  String get errorPurchaseUnknownProduct =>
      'This product is not available as a plan.';

  @override
  String get errorVerificationUnavailable =>
      'Purchase verification is not available right now. You have not been charged for anything that is not confirmed; please try again later.';

  @override
  String get validationEmailRequired => 'Enter your email address.';

  @override
  String get validationEmailInvalid => 'Enter a valid email address.';

  @override
  String get validationPasswordRequired => 'Enter your password.';

  @override
  String get validationPasswordChoose => 'Choose a password.';

  @override
  String get validationPasswordShort => 'Use at least 8 characters.';

  @override
  String get validationPasswordComplexity =>
      'Include an uppercase letter, a lowercase letter and a number.';

  @override
  String get validationPasswordMismatch => 'Passwords do not match.';

  @override
  String get validationNameRequired => 'Enter your name.';

  @override
  String get validationNameTooLong => 'Use 100 characters or fewer.';

  @override
  String get validationReferralRequired => 'Enter a referral code.';

  @override
  String get authWelcomeBack => 'Welcome back';

  @override
  String authLoginSubtitle(String appName) {
    return 'Log in to continue to $appName';
  }

  @override
  String get authEmail => 'Email';

  @override
  String get authPassword => 'Password';

  @override
  String get authConfirmPassword => 'Confirm password';

  @override
  String get authFullName => 'Full name';

  @override
  String get authLogIn => 'Log in';

  @override
  String get authLogOut => 'Log out';

  @override
  String get authSignUp => 'Sign up';

  @override
  String get authNoAccount => 'Don\'t have an account?';

  @override
  String get authOr => 'Or continue with';

  @override
  String get authContinueWithGoogle => 'Continue with Google';

  @override
  String get authHaveAccount => 'Already have an account?';

  @override
  String get authCreateAccount => 'Create your account';

  @override
  String get authResendVerification => 'Resend verification email';

  @override
  String get authVerifyTitle => 'Verify your email';

  @override
  String authVerifyBodyEmail(String email) {
    return 'We sent a verification link to $email. Open it to activate your account, then log in.';
  }

  @override
  String get authVerifyBody =>
      'We sent you a verification link. Open it to activate your account, then log in.';

  @override
  String get authVerifySpamHint => 'Can\'t find it? Check your spam folder.';

  @override
  String get authVerifiedLogIn => 'I have verified, log in';

  @override
  String authResendCooldown(int seconds) {
    return 'Resend email (${seconds}s)';
  }

  @override
  String get authVerificationSent => 'Verification email sent.';

  @override
  String get authLogoutTitle => 'Log out?';

  @override
  String get authLogoutBody => 'You will need to log in again to use the app.';

  @override
  String splashConfigMissing(String keys) {
    return 'App configuration is missing: $keys. Run with --dart-define-from-file=.env.';
  }

  @override
  String get splashServerUnreachable =>
      'We could not reach the server. Check your connection.';

  @override
  String homeGreeting(String name) {
    return 'Hi, $name!';
  }

  @override
  String get homeGreetingFallback => 'there';

  @override
  String get homeBody => 'Open the camera to try filters and take photos.';

  @override
  String get homeOpenCamera => 'Open camera';

  @override
  String get homeGallery => 'Gallery';

  @override
  String get homeProfile => 'Profile';

  @override
  String get homeSettings => 'Settings';

  @override
  String get profileTitle => 'Profile';

  @override
  String get profileLoadFailed => 'Your profile could not be loaded.';

  @override
  String get profileEdit => 'Edit profile';

  @override
  String get profileSaveChanges => 'Save changes';

  @override
  String get profileUpdated => 'Profile updated.';

  @override
  String get profileFullName => 'Full name';

  @override
  String get profileLanguage => 'Language';

  @override
  String get profileReferralCode => 'Your referral code';

  @override
  String get profileCopyCode => 'Copy code';

  @override
  String get profileMemberSince => 'Member since';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsAccount => 'Account';

  @override
  String get settingsProfile => 'Profile settings';

  @override
  String get settingsPreferences => 'Preferences';

  @override
  String get settingsMembership => 'Membership';

  @override
  String get settingsHelpAbout => 'Help & information';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsSubscription => 'Subscription';

  @override
  String get settingsReferral => 'Refer & invite';

  @override
  String get settingsNotifications => 'Notifications';

  @override
  String get settingsHelp => 'Help & Support';

  @override
  String get settingsAbout => 'About the app';

  @override
  String get settingsTerms => 'Terms & Conditions';

  @override
  String get settingsPrivacy => 'Privacy Policy';

  @override
  String get languageTitle => 'Language';

  @override
  String get languageSystem => 'System default';

  @override
  String get languageSystemHint =>
      'Follows your device language when it is supported.';

  @override
  String get languageSyncFailed =>
      'Language changed on this device. It could not be saved to your account right now.';

  @override
  String get cameraAccessTitle => 'Camera access needed';

  @override
  String get cameraRestrictedTitle => 'Camera is restricted';

  @override
  String get cameraAccessBody =>
      'Allow camera access to preview yourself and use filters. Photos stay on your device.';

  @override
  String get cameraRestrictedBody =>
      'Camera access is restricted on this device.';

  @override
  String get cameraAllow => 'Allow camera';

  @override
  String get cameraPromptHint =>
      'If the permission prompt does not appear, enable Camera in Settings.';

  @override
  String get cameraUnavailableTitle => 'Camera unavailable';

  @override
  String get cameraNoneTitle => 'No camera found';

  @override
  String get cameraNoneBody => 'No camera was found on this device.';

  @override
  String get cameraStartFailed => 'The camera could not be started.';

  @override
  String get cameraClose => 'Close camera';

  @override
  String get cameraTrackingShow => 'Show tracking debug';

  @override
  String get cameraTrackingHide => 'Hide tracking debug';

  @override
  String cameraFlashLabel(String mode) {
    return 'Flash: $mode';
  }

  @override
  String get cameraFlashOff => 'off';

  @override
  String get cameraFlashAuto => 'auto';

  @override
  String get cameraFlashOn => 'on';

  @override
  String get cameraFilters => 'Filters';

  @override
  String get cameraSwitch => 'Switch camera';

  @override
  String get cameraTakePhoto => 'Take photo';

  @override
  String get cameraGallery => 'Gallery';

  @override
  String get cameraFaceTracked => 'Face tracked';

  @override
  String get cameraFaceLost => 'Face lost';

  @override
  String get cameraFaceSearching => 'Looking for a face…';

  @override
  String get cameraSaved => 'Saved to your photos.';

  @override
  String get cameraNoticeFlash => 'Flash is not available on this camera.';

  @override
  String get cameraNoticeTracking =>
      'Face tracking is unavailable on this device.';

  @override
  String get cameraNoticeSnapUnavailable =>
      'Snap and 3D filters are not available on this device.';

  @override
  String get cameraSource2d => '2D Filters';

  @override
  String get cameraSourceSnap => 'Snap AR';

  @override
  String get exploreSearchHint => 'Search filters';

  @override
  String get exploreChipHairstyles => 'Hairstyles';

  @override
  String get exploreChipBeards => 'Beards';

  @override
  String get exploreChipSnap => 'Snap Lenses';

  @override
  String get exploreTryOn => 'Try On';

  @override
  String get exploreNoResults => 'No filters match your search.';

  @override
  String get exploreClearSearch => 'Clear search';

  @override
  String get cameraNoticeEngine =>
      'Filters are not available yet: the AR engine is not set up.';

  @override
  String cameraNoticeFilterGone(String name) {
    return '\"$name\" is no longer available.';
  }

  @override
  String cameraNoticeFilterOffline(String name) {
    return 'Could not download \"$name\". Check your connection and try again.';
  }

  @override
  String cameraNoticeFilterLoad(String name) {
    return 'Could not load \"$name\". Please try again.';
  }

  @override
  String cameraNoticeFilterApply(String name) {
    return 'Could not apply \"$name\".';
  }

  @override
  String get captureFailed => 'The photo could not be taken.';

  @override
  String get captureFilterUnsupported =>
      'Filters cannot be applied to photos yet, so nothing was saved.';

  @override
  String get captureFilterNotApplied =>
      'The filter could not be applied to the photo, so nothing was saved.';

  @override
  String get photoAccessSave =>
      'Allow photo access in Settings to save pictures to your gallery.';

  @override
  String get photoAccessPick =>
      'Allow photo access in Settings to choose a picture from your gallery.';

  @override
  String get photoStorageFull => 'Not enough free storage to save the photo.';

  @override
  String get photoInvalid => 'The photo could not be read.';

  @override
  String get photoUnsupportedSave => 'This photo format cannot be saved.';

  @override
  String get photoUnsupportedPick =>
      'That file type is not supported. Choose a JPEG, PNG, WebP or GIF photo.';

  @override
  String get photoSaveFailed => 'The photo could not be saved.';

  @override
  String get photoGalleryOpenFailed => 'The gallery could not be opened.';

  @override
  String get filtersEngineNotice =>
      'The AR filter engine is not set up yet, so filters cannot be applied.';

  @override
  String get filtersLoadFailed => 'Filters could not be loaded.';

  @override
  String get filtersEmpty => 'No filters available yet.';

  @override
  String get filtersNone => 'None';

  @override
  String get filtersAll => 'All';

  @override
  String get galleryTitle => 'Gallery';

  @override
  String get galleryNoPhoto => 'No photo selected';

  @override
  String galleryNoPhotoBody(String album) {
    return 'Choose a picture from your gallery. Photos you take with this app are saved to the \"$album\" album.';
  }

  @override
  String get galleryChoose => 'Choose from gallery';

  @override
  String get galleryOpenPhotos => 'Open photos app';

  @override
  String get galleryAccessOff => 'Photo access is off';

  @override
  String get galleryUnsupported => 'Unsupported file';

  @override
  String get gallerySomethingWrong => 'Something went wrong';

  @override
  String get galleryCannotShow => 'This photo cannot be shown';

  @override
  String get galleryTryDifferent => 'Try a different picture.';

  @override
  String get galleryPhotosAppFailed => 'The photos app could not be opened.';

  @override
  String get referralTitle => 'Refer & invite';

  @override
  String get referralYourCode => 'Your referral code';

  @override
  String get referralCopyCode => 'Copy code';

  @override
  String get referralCopied => 'Referral code copied.';

  @override
  String get referralShare => 'Share invite';

  @override
  String referralShareText(String appName, String code) {
    return 'Join me on $appName! Use my referral code $code when you sign up.';
  }

  @override
  String referralShareTextLink(String appName, String code, String link) {
    return 'Join me on $appName! Use my referral code $code when you sign up. $link';
  }

  @override
  String referralTotal(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count friends have joined',
      one: '1 friend has joined',
      zero: 'No friends have joined yet',
    );
    return '$_temp0';
  }

  @override
  String get referralApplyTitle => 'Have a referral code?';

  @override
  String get referralApplyHint =>
      'Enter a friend\'s code. You can only do this once.';

  @override
  String get referralApplyField => 'Referral code';

  @override
  String get referralApplyButton => 'Apply code';

  @override
  String get referralApplied => 'Referral code applied.';

  @override
  String get referralAlreadyApplied => 'You joined with a referral code.';

  @override
  String get referralHistory => 'Referral history';

  @override
  String get referralHistoryEmpty =>
      'When friends join with your code, they will appear here.';

  @override
  String get referralStatusJoined => 'Joined';

  @override
  String referralJoinedOn(String date) {
    return 'Joined on $date';
  }

  @override
  String referralFriend(int number) {
    return 'Friend $number';
  }

  @override
  String get referralLoadFailed => 'Your referral details could not be loaded.';

  @override
  String get referralPrivacyNote =>
      'For privacy, friends are shown without names.';

  @override
  String get subTitle => 'Subscription';

  @override
  String get subCurrent => 'Current subscription';

  @override
  String get subNone => 'You don\'t have an active subscription.';

  @override
  String subActiveUntil(String plan, String date) {
    return '$plan · valid until $date';
  }

  @override
  String subCancelledUntil(String plan, String date) {
    return '$plan · cancelled, access until $date';
  }

  @override
  String get subStatusActive => 'Active';

  @override
  String get subStatusCancelled => 'Cancelled';

  @override
  String get subStatusExpired => 'Expired';

  @override
  String get subExpiredNotice =>
      'Your subscription has expired. Choose a plan to subscribe again.';

  @override
  String get subPlans => 'Plans';

  @override
  String get subPlansEmpty => 'No plans are available right now.';

  @override
  String get subPlansLoadFailed => 'Plans could not be loaded.';

  @override
  String subDurationDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String subPriceFor(String price, String duration) {
    return '$price for $duration';
  }

  @override
  String get subSubscribe => 'Subscribe';

  @override
  String get subCurrentPlanBadge => 'Your plan';

  @override
  String get subNotInStore => 'Not available on this device';

  @override
  String get subStoreUnavailable =>
      'The store is not available. Check that you are signed in to Google Play or the App Store and try again.';

  @override
  String get subRestore => 'Restore purchases';

  @override
  String get subRestoring => 'Checking your purchases…';

  @override
  String get subRestoreNone => 'No purchases to restore.';

  @override
  String get subRestoreDone => 'Your purchases were checked.';

  @override
  String get subVerifying => 'Confirming your purchase with the store…';

  @override
  String get subSuccess => 'Thank you! Your subscription is active.';

  @override
  String get subPending =>
      'Your purchase is pending. We\'ll activate it once the store confirms payment.';

  @override
  String get subCancelled => 'Purchase cancelled.';

  @override
  String get subFailed => 'The purchase could not be completed.';

  @override
  String get subVerifyFailed =>
      'We could not confirm your purchase yet. If you were charged, tap Restore purchases or try again later.';

  @override
  String get subHistory => 'Subscription history';

  @override
  String get subHistoryEmpty => 'No subscriptions yet.';

  @override
  String subHistoryRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String get subManage => 'Manage in the store';

  @override
  String get subManageHint =>
      'To cancel or change a subscription, use your Google Play or App Store subscription settings.';

  @override
  String get subStoreLoadingPrices =>
      'Prices come from the store and may differ by country.';

  @override
  String get notifTitle => 'Notifications';

  @override
  String get notifEmpty => 'No notifications yet.';

  @override
  String get notifLoadFailed => 'Notifications could not be loaded.';

  @override
  String notifUnread(int count) {
    return '$count unread';
  }

  @override
  String get notifPushTitle => 'Push notifications';

  @override
  String get notifPushOn => 'Notifications are on for this device.';

  @override
  String get notifPushOff =>
      'Turn on notifications to hear about new filters and offers.';

  @override
  String get notifPushDenied =>
      'Notifications are blocked for this app. Enable them in Settings.';

  @override
  String get notifPushNotConfigured =>
      'Push notifications are not set up in this build.';

  @override
  String get notifPushFailed =>
      'This device could not be registered for notifications. Please try again.';

  @override
  String get notifEnable => 'Turn on notifications';

  @override
  String get supportTitle => 'Help & Support';

  @override
  String get supportIntro =>
      'Need help? Get in touch and we\'ll get back to you.';

  @override
  String get supportEmailUs => 'Email us';

  @override
  String get supportVisitSite => 'Visit our support website';

  @override
  String get supportContactInfo => 'Contact information';

  @override
  String get supportNotProvided =>
      'Contact details have not been provided yet.';

  @override
  String get supportCopyEmail => 'Copy email address';

  @override
  String get supportEmailCopied => 'Email address copied.';

  @override
  String supportNoEmailApp(String email) {
    return 'No email app is available. You can write to us at $email.';
  }

  @override
  String supportEmailSubject(String appName) {
    return '$appName support';
  }

  @override
  String get linkOpenFailed => 'The link could not be opened.';

  @override
  String get aboutTitle => 'About the app';

  @override
  String get aboutTagline => 'Snapchat-style camera filters for your photos.';

  @override
  String aboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String aboutCompany(String company) {
    return 'Developed by $company';
  }

  @override
  String get aboutEmailUs => 'Email us';

  @override
  String get aboutVisitWebsite => 'Visit our website';

  @override
  String get aboutFollowInstagram => 'Follow us on Instagram';

  @override
  String get legalTermsTitle => 'Terms & Conditions';

  @override
  String get legalPrivacyTitle => 'Privacy Policy';

  @override
  String legalPlaceholder(String document) {
    return 'The $document text will be published here once the final approved version is provided.';
  }

  @override
  String get legalReadOnline => 'Read online';

  @override
  String get legalDocTerms => 'Terms & Conditions';

  @override
  String get legalDocPrivacy => 'Privacy Policy';

  @override
  String get notifView => 'View';

  @override
  String get settingsMyProfile => 'My profile';

  @override
  String get settingsSecurity => 'Account security';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsPrivacyAccount => 'Privacy & account';

  @override
  String get settingsAboutApp => 'About the app';

  @override
  String get settingsNotificationSettings => 'Notification settings';

  @override
  String get commonRemove => 'Remove';

  @override
  String get commonSave => 'Save';

  @override
  String get profileEmail => 'Email';

  @override
  String get profilePhone => 'Phone number';

  @override
  String get profilePhoneHint => 'Optional, e.g. +91 98765 43210';

  @override
  String get profileDob => 'Date of birth';

  @override
  String get profileDobHint => 'Optional';

  @override
  String get profileDobPick => 'Choose a date';

  @override
  String get profileDobClear => 'Clear date';

  @override
  String get profileChangeEmail => 'Change email';

  @override
  String get profilePersonalDetails => 'Personal details';

  @override
  String get profilePhotoAdd => 'Add photo';

  @override
  String get profilePhotoChange => 'Change photo';

  @override
  String get profilePhotoRemove => 'Remove photo';

  @override
  String get profilePhotoGallery => 'Choose from gallery';

  @override
  String get profilePhotoCamera => 'Take a photo';

  @override
  String get profilePhotoUpdated => 'Profile photo updated.';

  @override
  String get profilePhotoRemoved => 'Profile photo removed.';

  @override
  String get profilePhotoRemoveTitle => 'Remove your profile photo?';

  @override
  String get profilePhotoAccess =>
      'Allow camera or photo access in Settings to choose a picture.';

  @override
  String get validationPhoneInvalid => 'Enter a valid phone number.';

  @override
  String get securityTitle => 'Account security';

  @override
  String get securityChangePassword => 'Change password';

  @override
  String get securityChangePasswordSub =>
      'Choose a new password for your account.';

  @override
  String get securityChangeEmail => 'Change email';

  @override
  String securityChangeEmailSub(String email) {
    return 'Your current email: $email';
  }

  @override
  String get securityCurrentPassword => 'Current password';

  @override
  String get securityNewPassword => 'New password';

  @override
  String get securityConfirmNewPassword => 'Confirm new password';

  @override
  String get securityUpdatePassword => 'Update password';

  @override
  String get securityPasswordChanged => 'Your password was changed.';

  @override
  String get securityCurrentPasswordWrong =>
      'The current password is not correct.';

  @override
  String get securityNewEmail => 'New email address';

  @override
  String get securityEmailInfo =>
      'We send a confirmation link to the new address, and to your current one. Your email changes only after you open the link.';

  @override
  String get securityConfirmItsYou =>
      'Enter your password to confirm it is you.';

  @override
  String get securitySendLink => 'Send confirmation link';

  @override
  String securityEmailRequested(String email) {
    return 'Check your inbox: we sent a confirmation link to $email. Your email changes after you confirm.';
  }

  @override
  String get validationEmailSame => 'That is already your email address.';

  @override
  String get appearanceTitle => 'Appearance';

  @override
  String get appearanceLight => 'Light';

  @override
  String get appearanceDark => 'Dark';

  @override
  String get appearanceSystem => 'System default';

  @override
  String get appearanceSystemHint =>
      'Follows your device\'s light or dark setting.';

  @override
  String get appearanceSyncFailed =>
      'Appearance changed on this device. It could not be saved to your account.';

  @override
  String get notifSettingsPush => 'Push notifications';

  @override
  String get notifSettingsPushSub =>
      'Get messages about new filters and offers on your phone.';

  @override
  String get notifSettingsPushOffHint =>
      'With this off, messages still appear in your notification inbox.';

  @override
  String get notifSettingsThisDevice => 'This device';

  @override
  String get notifSettingsInbox => 'Notification inbox';

  @override
  String get notifSettingsLoadFailed =>
      'Your notification settings could not be loaded.';

  @override
  String get privacyTitle => 'Privacy & account';

  @override
  String get privacyDataHeading => 'Your information';

  @override
  String privacyDataBody(String appName) {
    return '$appName stores your account details (name, email, optional phone number and date of birth, profile photo), your language and appearance choices, subscriptions and referrals. Photos you take with filters stay on your device.';
  }

  @override
  String get privacyAdChoices => 'Ad privacy choices';

  @override
  String get privacyAdChoicesSub => 'Review how ads are personalised for you.';

  @override
  String get privacyDeleteAccount => 'Delete account';

  @override
  String get privacyDeleteAccountSub =>
      'Permanently delete your account and its data.';

  @override
  String get deleteWarnTitle => 'This cannot be undone';

  @override
  String deleteWarnBody(String appName) {
    return 'Deleting your account permanently removes your profile, photo, preferences, referrals, subscription records and notifications from $appName.';
  }

  @override
  String get deleteSubscriptionWarning =>
      'You have an active subscription. Deleting your account does not cancel billing. Cancel it in Google Play or the App Store first, or you may still be charged.';

  @override
  String get deleteEnterPassword => 'Enter your password to confirm';

  @override
  String get deleteUnderstand =>
      'I understand my account will be deleted permanently.';

  @override
  String get deleteButton => 'Delete my account permanently';

  @override
  String get deleteConfirmTitle => 'Delete your account?';

  @override
  String get deleteConfirmBody => 'This is your last chance to cancel.';

  @override
  String get noticeAccountDeleted => 'Your account has been deleted.';

  @override
  String get errorSamePassword =>
      'Choose a password different from your current one.';

  @override
  String get errorReauthNeeded => 'Please log in again to make this change.';

  @override
  String get errorWrongPassword => 'That password is not correct.';

  @override
  String get errorAdminCannotDelete =>
      'Administrator accounts cannot be deleted here. Ask another administrator to change your role first.';

  @override
  String get errorPhotoUpload =>
      'The photo could not be uploaded. Please try again.';

  @override
  String get onboardingSkip => 'Skip';

  @override
  String get onboardingBack => 'Back';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingGetStarted => 'Get Started';

  @override
  String get onboardingStartExploring => 'Start Exploring';

  @override
  String onboardingPageOf(int current, int total) {
    return 'Page $current of $total';
  }

  @override
  String get onboardingTitle1 => 'Find Your *New Look*';

  @override
  String get onboardingSubtitle1 =>
      'Try amazing hairstyles and beard styles with AI filters.';

  @override
  String get onboardingTitle2 => 'Your Hair.\n*Your Style.*';

  @override
  String get onboardingSubtitle2 =>
      'Explore 100+ hairstyle options from classic cuts to modern trends.';

  @override
  String get onboardingTitle3 => 'Complete Your *Look*.';

  @override
  String get onboardingSubtitle3 =>
      'Try different beard styles and find the perfect match for your face.';

  @override
  String get onboardingTitle4 => 'See It. *Try It.* Love It.';

  @override
  String get onboardingSubtitle4 =>
      'Use your camera to preview hairstyles and beard looks in real time.';

  @override
  String get authTagline => 'Find Your New Look';

  @override
  String get authSignUpSubtitle => 'Get started and explore new styles';

  @override
  String get settingsSecuritySubtitle => 'Password and email';

  @override
  String get settingsNotificationsSubtitle => 'Manage alerts & updates';

  @override
  String get settingsSubscriptionSubtitle => 'Manage your plan';

  @override
  String get settingsReferralSubtitle => 'Invite friends & earn rewards';

  @override
  String get settingsPrivacySubtitle => 'Data, privacy and account control';

  @override
  String get settingsHelpSubtitle => 'Get help or contact us';

  @override
  String get settingsAboutSubtitle => 'App version, terms & more';

  @override
  String get homeNavHome => 'Home';

  @override
  String get homeNavExplore => 'Explore';

  @override
  String get homeHairStyles => 'Hair Styles';

  @override
  String get homeBeardStyles => 'Beard Styles';

  @override
  String get homeFaceFilters => 'Face Filters';

  @override
  String get homeCategories => 'Categories';

  @override
  String get homeExploreFilters => 'Explore Filters';

  @override
  String get homeTrending => 'Trending Looks';

  @override
  String get homePopular => 'Popular Collections';

  @override
  String get homeSeeAll => 'See All';

  @override
  String homeLooksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Looks',
      one: '1 Look',
    );
    return '$_temp0';
  }

  @override
  String get homeTryNow => 'Try Your Look Now';

  @override
  String get homeAddFavourite => 'Add to favourites';

  @override
  String get homeRemoveFavourite => 'Remove from favourites';

  @override
  String get homeSectionLoadFailed => 'Couldn\'t load looks right now.';

  @override
  String get homeNoLooks => 'No looks available yet.';

  @override
  String get exploreTitle => 'Explore';

  @override
  String get exploreChip3dAr => '3D AR';

  @override
  String get exploreChipLegacy2d => 'Legacy 2D Filters';

  @override
  String get cameraNoticeCustomUnavailable =>
      '3D hairstyles and beards are not available on this device.';

  @override
  String get settingsCustomModelsTitle => '3D filter storage';

  @override
  String settingsCustomModelsSubtitle(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count filters saved, $size',
      one: '1 filter saved, $size',
      zero: 'Nothing saved yet',
    );
    return '$_temp0';
  }

  @override
  String get settingsCustomModelsClear => 'Clear saved 3D filters';

  @override
  String get settingsCustomModelsClearBody =>
      'This frees the space they use. They are saved again automatically when needed. Your photos, account and settings are not touched.';

  @override
  String get settingsCustomModelsCleared => 'Saved 3D filters cleared.';

  @override
  String get customFilterBundled => 'Included';

  @override
  String get connTitle => 'No internet connection';

  @override
  String get connBodyStart =>
      'New Looks needs an active internet connection to work. Check your Wi-Fi or mobile data, then try again.';

  @override
  String get connBodyUnreachable =>
      'We couldn\'t reach New Looks. Check that your Wi-Fi or mobile data is working, then try again.';

  @override
  String get connTitleLost => 'Connection lost';

  @override
  String get connBodyLost =>
      'Your connection dropped. Your session and your place in the app are safe: New Looks continues automatically as soon as you are back online.';

  @override
  String get connRetry => 'Retry';

  @override
  String get connChecking => 'Checking connection…';

  @override
  String get connAutoNote => 'We keep checking in the background.';

  @override
  String get settingsCustomModelsExplain =>
      '3D hairstyles and beards are saved here automatically while you are online, so they open faster. New Looks always needs an internet connection: saved filters do not work offline.';

  @override
  String get lookPreviewButton => 'Preview Complete Look';

  @override
  String get lookTitle => 'Complete Look';

  @override
  String get lookIntro =>
      'Mix one hairstyle, one beard and one moustache. They are shown together on your face.';

  @override
  String get lookIntroPhoto =>
      'Mix one hairstyle, one beard and one moustache. They are shown together on this photo.';

  @override
  String get lookSlotHair => 'Hairstyle';

  @override
  String get lookSlotBeard => 'Beard';

  @override
  String get lookSlotMoustache => 'Moustache';

  @override
  String get lookNone => 'None';

  @override
  String get lookEmptySlot => 'Nothing selected';

  @override
  String lookRemove(String name) {
    return 'Remove $name';
  }

  @override
  String get lookResetAll => 'Reset all';

  @override
  String get lookClose => 'Done';

  @override
  String lookIncludedIn(String name) {
    return 'Already included in $name';
  }

  @override
  String get lookNoStyles => 'No styles available yet.';

  @override
  String lookMoustacheReplaced(String beard, String moustache) {
    return '$beard already has a moustache, so $moustache was removed.';
  }

  @override
  String lookBeardHasMoustache(String beard, String moustache) {
    return '$beard already has a moustache. Remove it or pick a chin-only beard to add $moustache.';
  }

  @override
  String get chipMoustaches => 'Moustaches';

  @override
  String get galleryTryTitle => 'Try looks on this photo';

  @override
  String get galleryTryIntro =>
      'Choose a photo from your gallery, then try hairstyles, beards and moustaches on it. Your original photo is never changed.';

  @override
  String get galleryTryButton => 'Try hairstyles & beards';

  @override
  String get galleryTryNote =>
      'This is a still-photo preview: New Looks finds the face in your photo once and fits the 3D styles to it. Unlike the live camera, it does not follow movement.';

  @override
  String get galleryTryCapturedNote =>
      'Photos you take with New Looks stay in your \"New Looks\" album. Open Photos to see them.';

  @override
  String get galleryTryUnavailable =>
      'Trying looks on a photo is not available on this device yet. You can still choose and view photos, and use the live camera.';

  @override
  String get galleryTryNoFace =>
      'We could not find a clear face in this photo. Try a photo where the face is front-facing and well lit.';

  @override
  String get galleryTryFailed =>
      'This photo could not be prepared. Try a different one.';

  @override
  String get galleryTryFinding => 'Finding the face…';

  @override
  String get galleryTrySave => 'Save preview';

  @override
  String get galleryTryChange => 'Change photo';

  @override
  String get galleryTrySaved => 'Preview saved to your photos.';

  @override
  String get galleryTrySaveFailed => 'The preview could not be saved.';

  @override
  String get galleryTryStillBadge => 'Still photo';
}
