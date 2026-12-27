import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('hi'),
  ];

  /// No description provided for @commonTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get commonTryAgain;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// No description provided for @commonCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get commonCopy;

  /// No description provided for @commonOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get commonOpenSettings;

  /// No description provided for @commonLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get commonLoading;

  /// No description provided for @commonNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get commonNotSet;

  /// No description provided for @commonComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get commonComingSoon;

  /// No description provided for @errorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Unable to reach the server. Check your connection.'**
  String get errorNetwork;

  /// No description provided for @errorTimeout.
  ///
  /// In en, this message translates to:
  /// **'The server took too long to respond. Please try again.'**
  String get errorTimeout;

  /// No description provided for @errorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorUnknown;

  /// No description provided for @errorInvalidCredentials.
  ///
  /// In en, this message translates to:
  /// **'Incorrect email or password.'**
  String get errorInvalidCredentials;

  /// No description provided for @errorEmailNotConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Your email is not verified yet. Check your inbox for the verification link.'**
  String get errorEmailNotConfirmed;

  /// No description provided for @errorUserExists.
  ///
  /// In en, this message translates to:
  /// **'An account with this email already exists. Try logging in.'**
  String get errorUserExists;

  /// No description provided for @errorWeakPassword.
  ///
  /// In en, this message translates to:
  /// **'That password is too weak. Use at least 8 characters with upper-case, lower-case and a number.'**
  String get errorWeakPassword;

  /// No description provided for @errorSignupDisabled.
  ///
  /// In en, this message translates to:
  /// **'Sign-ups are currently disabled.'**
  String get errorSignupDisabled;

  /// No description provided for @errorRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Please wait a moment and try again.'**
  String get errorRateLimited;

  /// No description provided for @errorInvalidInput.
  ///
  /// In en, this message translates to:
  /// **'Please check the details you entered.'**
  String get errorInvalidInput;

  /// No description provided for @errorAuthFailed.
  ///
  /// In en, this message translates to:
  /// **'Authentication failed. Please try again.'**
  String get errorAuthFailed;

  /// No description provided for @errorSessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your session has expired. Please log in again.'**
  String get errorSessionExpired;

  /// No description provided for @errorAssetDownload.
  ///
  /// In en, this message translates to:
  /// **'The filter file could not be downloaded.'**
  String get errorAssetDownload;

  /// No description provided for @errorInvalidReferral.
  ///
  /// In en, this message translates to:
  /// **'This referral code is not valid.'**
  String get errorInvalidReferral;

  /// No description provided for @errorSelfReferral.
  ///
  /// In en, this message translates to:
  /// **'You cannot use your own referral code.'**
  String get errorSelfReferral;

  /// No description provided for @errorReferralUsed.
  ///
  /// In en, this message translates to:
  /// **'You have already used a referral code.'**
  String get errorReferralUsed;

  /// No description provided for @errorPurchaseClaimed.
  ///
  /// In en, this message translates to:
  /// **'This purchase is already linked to another account.'**
  String get errorPurchaseClaimed;

  /// No description provided for @errorPurchaseOtherAccount.
  ///
  /// In en, this message translates to:
  /// **'This purchase was made with a different account.'**
  String get errorPurchaseOtherAccount;

  /// No description provided for @errorPurchaseInvalid.
  ///
  /// In en, this message translates to:
  /// **'The store did not recognise this purchase.'**
  String get errorPurchaseInvalid;

  /// No description provided for @errorPurchasePending.
  ///
  /// In en, this message translates to:
  /// **'This purchase is still pending payment.'**
  String get errorPurchasePending;

  /// No description provided for @errorPurchaseUnknownProduct.
  ///
  /// In en, this message translates to:
  /// **'This product is not available as a plan.'**
  String get errorPurchaseUnknownProduct;

  /// No description provided for @errorVerificationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Purchase verification is not available right now. You have not been charged for anything that is not confirmed; please try again later.'**
  String get errorVerificationUnavailable;

  /// No description provided for @validationEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your email address.'**
  String get validationEmailRequired;

  /// No description provided for @validationEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get validationEmailInvalid;

  /// No description provided for @validationPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get validationPasswordRequired;

  /// No description provided for @validationPasswordChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a password.'**
  String get validationPasswordChoose;

  /// No description provided for @validationPasswordShort.
  ///
  /// In en, this message translates to:
  /// **'Use at least 8 characters.'**
  String get validationPasswordShort;

  /// No description provided for @validationPasswordComplexity.
  ///
  /// In en, this message translates to:
  /// **'Include an uppercase letter, a lowercase letter and a number.'**
  String get validationPasswordComplexity;

  /// No description provided for @validationPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get validationPasswordMismatch;

  /// No description provided for @validationNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your name.'**
  String get validationNameRequired;

  /// No description provided for @validationNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Use 100 characters or fewer.'**
  String get validationNameTooLong;

  /// No description provided for @validationReferralRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a referral code.'**
  String get validationReferralRequired;

  /// No description provided for @authWelcomeBack.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get authWelcomeBack;

  /// No description provided for @authLoginSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Log in to continue to {appName}'**
  String authLoginSubtitle(String appName);

  /// No description provided for @authEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get authEmail;

  /// No description provided for @authPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get authPassword;

  /// No description provided for @authConfirmPassword.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get authConfirmPassword;

  /// No description provided for @authFullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get authFullName;

  /// No description provided for @authLogIn.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get authLogIn;

  /// No description provided for @authLogOut.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get authLogOut;

  /// No description provided for @authSignUp.
  ///
  /// In en, this message translates to:
  /// **'Sign up'**
  String get authSignUp;

  /// No description provided for @authNoAccount.
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account?'**
  String get authNoAccount;

  /// No description provided for @authOr.
  ///
  /// In en, this message translates to:
  /// **'Or continue with'**
  String get authOr;

  /// No description provided for @authContinueWithGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get authContinueWithGoogle;

  /// No description provided for @authHaveAccount.
  ///
  /// In en, this message translates to:
  /// **'Already have an account?'**
  String get authHaveAccount;

  /// No description provided for @authCreateAccount.
  ///
  /// In en, this message translates to:
  /// **'Create your account'**
  String get authCreateAccount;

  /// No description provided for @authResendVerification.
  ///
  /// In en, this message translates to:
  /// **'Resend verification email'**
  String get authResendVerification;

  /// No description provided for @authVerifyTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your email'**
  String get authVerifyTitle;

  /// No description provided for @authVerifyBodyEmail.
  ///
  /// In en, this message translates to:
  /// **'We sent a verification link to {email}. Open it to activate your account, then log in.'**
  String authVerifyBodyEmail(String email);

  /// No description provided for @authVerifyBody.
  ///
  /// In en, this message translates to:
  /// **'We sent you a verification link. Open it to activate your account, then log in.'**
  String get authVerifyBody;

  /// No description provided for @authVerifySpamHint.
  ///
  /// In en, this message translates to:
  /// **'Can\'t find it? Check your spam folder.'**
  String get authVerifySpamHint;

  /// No description provided for @authVerifiedLogIn.
  ///
  /// In en, this message translates to:
  /// **'I have verified, log in'**
  String get authVerifiedLogIn;

  /// No description provided for @authResendCooldown.
  ///
  /// In en, this message translates to:
  /// **'Resend email ({seconds}s)'**
  String authResendCooldown(int seconds);

  /// No description provided for @authVerificationSent.
  ///
  /// In en, this message translates to:
  /// **'Verification email sent.'**
  String get authVerificationSent;

  /// No description provided for @authLogoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Log out?'**
  String get authLogoutTitle;

  /// No description provided for @authLogoutBody.
  ///
  /// In en, this message translates to:
  /// **'You will need to log in again to use the app.'**
  String get authLogoutBody;

  /// No description provided for @splashConfigMissing.
  ///
  /// In en, this message translates to:
  /// **'App configuration is missing: {keys}. Run with --dart-define-from-file=.env.'**
  String splashConfigMissing(String keys);

  /// No description provided for @splashServerUnreachable.
  ///
  /// In en, this message translates to:
  /// **'We could not reach the server. Check your connection.'**
  String get splashServerUnreachable;

  /// No description provided for @homeGreeting.
  ///
  /// In en, this message translates to:
  /// **'Hi, {name}!'**
  String homeGreeting(String name);

  /// No description provided for @homeGreetingFallback.
  ///
  /// In en, this message translates to:
  /// **'there'**
  String get homeGreetingFallback;

  /// No description provided for @homeBody.
  ///
  /// In en, this message translates to:
  /// **'Open the camera to try filters and take photos.'**
  String get homeBody;

  /// No description provided for @homeOpenCamera.
  ///
  /// In en, this message translates to:
  /// **'Open camera'**
  String get homeOpenCamera;

  /// No description provided for @homeGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get homeGallery;

  /// No description provided for @homeProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get homeProfile;

  /// No description provided for @homeSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get homeSettings;

  /// No description provided for @profileTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTitle;

  /// No description provided for @profileLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Your profile could not be loaded.'**
  String get profileLoadFailed;

  /// No description provided for @profileEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get profileEdit;

  /// No description provided for @profileSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get profileSaveChanges;

  /// No description provided for @profileUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile updated.'**
  String get profileUpdated;

  /// No description provided for @profileFullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get profileFullName;

  /// No description provided for @profileLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get profileLanguage;

  /// No description provided for @profileReferralCode.
  ///
  /// In en, this message translates to:
  /// **'Your referral code'**
  String get profileReferralCode;

  /// No description provided for @profileCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get profileCopyCode;

  /// No description provided for @profileMemberSince.
  ///
  /// In en, this message translates to:
  /// **'Member since'**
  String get profileMemberSince;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settingsAccount;

  /// No description provided for @settingsProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile settings'**
  String get settingsProfile;

  /// No description provided for @settingsPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get settingsPreferences;

  /// No description provided for @settingsMembership.
  ///
  /// In en, this message translates to:
  /// **'Membership'**
  String get settingsMembership;

  /// No description provided for @settingsHelpAbout.
  ///
  /// In en, this message translates to:
  /// **'Help & information'**
  String get settingsHelpAbout;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsSubscription.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get settingsSubscription;

  /// No description provided for @settingsReferral.
  ///
  /// In en, this message translates to:
  /// **'Refer & invite'**
  String get settingsReferral;

  /// No description provided for @settingsNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get settingsNotifications;

  /// No description provided for @settingsHelp.
  ///
  /// In en, this message translates to:
  /// **'Help & Support'**
  String get settingsHelp;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About the app'**
  String get settingsAbout;

  /// No description provided for @settingsTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms & Conditions'**
  String get settingsTerms;

  /// No description provided for @settingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get settingsPrivacy;

  /// No description provided for @languageTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languageTitle;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get languageSystem;

  /// No description provided for @languageSystemHint.
  ///
  /// In en, this message translates to:
  /// **'Follows your device language when it is supported.'**
  String get languageSystemHint;

  /// No description provided for @languageSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Language changed on this device. It could not be saved to your account right now.'**
  String get languageSyncFailed;

  /// No description provided for @cameraAccessTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera access needed'**
  String get cameraAccessTitle;

  /// No description provided for @cameraRestrictedTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera is restricted'**
  String get cameraRestrictedTitle;

  /// No description provided for @cameraAccessBody.
  ///
  /// In en, this message translates to:
  /// **'Allow camera access to preview yourself and use filters. Photos stay on your device.'**
  String get cameraAccessBody;

  /// No description provided for @cameraRestrictedBody.
  ///
  /// In en, this message translates to:
  /// **'Camera access is restricted on this device.'**
  String get cameraRestrictedBody;

  /// No description provided for @cameraAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow camera'**
  String get cameraAllow;

  /// No description provided for @cameraPromptHint.
  ///
  /// In en, this message translates to:
  /// **'If the permission prompt does not appear, enable Camera in Settings.'**
  String get cameraPromptHint;

  /// No description provided for @cameraUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera unavailable'**
  String get cameraUnavailableTitle;

  /// No description provided for @cameraNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'No camera found'**
  String get cameraNoneTitle;

  /// No description provided for @cameraNoneBody.
  ///
  /// In en, this message translates to:
  /// **'No camera was found on this device.'**
  String get cameraNoneBody;

  /// No description provided for @cameraStartFailed.
  ///
  /// In en, this message translates to:
  /// **'The camera could not be started.'**
  String get cameraStartFailed;

  /// No description provided for @cameraClose.
  ///
  /// In en, this message translates to:
  /// **'Close camera'**
  String get cameraClose;

  /// No description provided for @cameraTrackingShow.
  ///
  /// In en, this message translates to:
  /// **'Show tracking debug'**
  String get cameraTrackingShow;

  /// No description provided for @cameraTrackingHide.
  ///
  /// In en, this message translates to:
  /// **'Hide tracking debug'**
  String get cameraTrackingHide;

  /// No description provided for @cameraFlashLabel.
  ///
  /// In en, this message translates to:
  /// **'Flash: {mode}'**
  String cameraFlashLabel(String mode);

  /// No description provided for @cameraFlashOff.
  ///
  /// In en, this message translates to:
  /// **'off'**
  String get cameraFlashOff;

  /// No description provided for @cameraFlashAuto.
  ///
  /// In en, this message translates to:
  /// **'auto'**
  String get cameraFlashAuto;

  /// No description provided for @cameraFlashOn.
  ///
  /// In en, this message translates to:
  /// **'on'**
  String get cameraFlashOn;

  /// No description provided for @cameraFilters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get cameraFilters;

  /// No description provided for @cameraSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch camera'**
  String get cameraSwitch;

  /// No description provided for @cameraTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get cameraTakePhoto;

  /// No description provided for @cameraGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get cameraGallery;

  /// No description provided for @cameraFaceTracked.
  ///
  /// In en, this message translates to:
  /// **'Face tracked'**
  String get cameraFaceTracked;

  /// No description provided for @cameraFaceLost.
  ///
  /// In en, this message translates to:
  /// **'Face lost'**
  String get cameraFaceLost;

  /// No description provided for @cameraFaceSearching.
  ///
  /// In en, this message translates to:
  /// **'Looking for a face…'**
  String get cameraFaceSearching;

  /// No description provided for @cameraSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to your photos.'**
  String get cameraSaved;

  /// No description provided for @cameraNoticeFlash.
  ///
  /// In en, this message translates to:
  /// **'Flash is not available on this camera.'**
  String get cameraNoticeFlash;

  /// No description provided for @cameraNoticeTracking.
  ///
  /// In en, this message translates to:
  /// **'Face tracking is unavailable on this device.'**
  String get cameraNoticeTracking;

  /// No description provided for @cameraNoticeSnapUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Snap and 3D filters are not available on this device.'**
  String get cameraNoticeSnapUnavailable;

  /// No description provided for @cameraSource2d.
  ///
  /// In en, this message translates to:
  /// **'2D Filters'**
  String get cameraSource2d;

  /// No description provided for @cameraSourceSnap.
  ///
  /// In en, this message translates to:
  /// **'Snap AR'**
  String get cameraSourceSnap;

  /// No description provided for @exploreSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search filters'**
  String get exploreSearchHint;

  /// No description provided for @exploreChipHairstyles.
  ///
  /// In en, this message translates to:
  /// **'Hairstyles'**
  String get exploreChipHairstyles;

  /// No description provided for @exploreChipBeards.
  ///
  /// In en, this message translates to:
  /// **'Beards'**
  String get exploreChipBeards;

  /// No description provided for @exploreChipSnap.
  ///
  /// In en, this message translates to:
  /// **'Snap Lenses'**
  String get exploreChipSnap;

  /// No description provided for @exploreTryOn.
  ///
  /// In en, this message translates to:
  /// **'Try On'**
  String get exploreTryOn;

  /// No description provided for @exploreNoResults.
  ///
  /// In en, this message translates to:
  /// **'No filters match your search.'**
  String get exploreNoResults;

  /// No description provided for @exploreClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get exploreClearSearch;

  /// No description provided for @cameraNoticeEngine.
  ///
  /// In en, this message translates to:
  /// **'Filters are not available yet: the AR engine is not set up.'**
  String get cameraNoticeEngine;

  /// No description provided for @cameraNoticeFilterGone.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" is no longer available.'**
  String cameraNoticeFilterGone(String name);

  /// No description provided for @cameraNoticeFilterOffline.
  ///
  /// In en, this message translates to:
  /// **'Could not download \"{name}\". Check your connection and try again.'**
  String cameraNoticeFilterOffline(String name);

  /// No description provided for @cameraNoticeFilterLoad.
  ///
  /// In en, this message translates to:
  /// **'Could not load \"{name}\". Please try again.'**
  String cameraNoticeFilterLoad(String name);

  /// No description provided for @cameraNoticeFilterApply.
  ///
  /// In en, this message translates to:
  /// **'Could not apply \"{name}\".'**
  String cameraNoticeFilterApply(String name);

  /// No description provided for @captureFailed.
  ///
  /// In en, this message translates to:
  /// **'The photo could not be taken.'**
  String get captureFailed;

  /// No description provided for @captureFilterUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Filters cannot be applied to photos yet, so nothing was saved.'**
  String get captureFilterUnsupported;

  /// No description provided for @captureFilterNotApplied.
  ///
  /// In en, this message translates to:
  /// **'The filter could not be applied to the photo, so nothing was saved.'**
  String get captureFilterNotApplied;

  /// No description provided for @photoAccessSave.
  ///
  /// In en, this message translates to:
  /// **'Allow photo access in Settings to save pictures to your gallery.'**
  String get photoAccessSave;

  /// No description provided for @photoAccessPick.
  ///
  /// In en, this message translates to:
  /// **'Allow photo access in Settings to choose a picture from your gallery.'**
  String get photoAccessPick;

  /// No description provided for @photoStorageFull.
  ///
  /// In en, this message translates to:
  /// **'Not enough free storage to save the photo.'**
  String get photoStorageFull;

  /// No description provided for @photoInvalid.
  ///
  /// In en, this message translates to:
  /// **'The photo could not be read.'**
  String get photoInvalid;

  /// No description provided for @photoUnsupportedSave.
  ///
  /// In en, this message translates to:
  /// **'This photo format cannot be saved.'**
  String get photoUnsupportedSave;

  /// No description provided for @photoUnsupportedPick.
  ///
  /// In en, this message translates to:
  /// **'That file type is not supported. Choose a JPEG, PNG, WebP or GIF photo.'**
  String get photoUnsupportedPick;

  /// No description provided for @photoSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The photo could not be saved.'**
  String get photoSaveFailed;

  /// No description provided for @photoGalleryOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'The gallery could not be opened.'**
  String get photoGalleryOpenFailed;

  /// No description provided for @filtersEngineNotice.
  ///
  /// In en, this message translates to:
  /// **'The AR filter engine is not set up yet, so filters cannot be applied.'**
  String get filtersEngineNotice;

  /// No description provided for @filtersLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Filters could not be loaded.'**
  String get filtersLoadFailed;

  /// No description provided for @filtersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No filters available yet.'**
  String get filtersEmpty;

  /// No description provided for @filtersNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get filtersNone;

  /// No description provided for @filtersAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filtersAll;

  /// No description provided for @galleryTitle.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get galleryTitle;

  /// No description provided for @galleryNoPhoto.
  ///
  /// In en, this message translates to:
  /// **'No photo selected'**
  String get galleryNoPhoto;

  /// No description provided for @galleryNoPhotoBody.
  ///
  /// In en, this message translates to:
  /// **'Choose a picture from your gallery. Photos you take with this app are saved to the \"{album}\" album.'**
  String galleryNoPhotoBody(String album);

  /// No description provided for @galleryChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get galleryChoose;

  /// No description provided for @galleryOpenPhotos.
  ///
  /// In en, this message translates to:
  /// **'Open photos app'**
  String get galleryOpenPhotos;

  /// No description provided for @galleryAccessOff.
  ///
  /// In en, this message translates to:
  /// **'Photo access is off'**
  String get galleryAccessOff;

  /// No description provided for @galleryUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Unsupported file'**
  String get galleryUnsupported;

  /// No description provided for @gallerySomethingWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get gallerySomethingWrong;

  /// No description provided for @galleryCannotShow.
  ///
  /// In en, this message translates to:
  /// **'This photo cannot be shown'**
  String get galleryCannotShow;

  /// No description provided for @galleryTryDifferent.
  ///
  /// In en, this message translates to:
  /// **'Try a different picture.'**
  String get galleryTryDifferent;

  /// No description provided for @galleryPhotosAppFailed.
  ///
  /// In en, this message translates to:
  /// **'The photos app could not be opened.'**
  String get galleryPhotosAppFailed;

  /// No description provided for @referralTitle.
  ///
  /// In en, this message translates to:
  /// **'Refer & invite'**
  String get referralTitle;

  /// No description provided for @referralYourCode.
  ///
  /// In en, this message translates to:
  /// **'Your referral code'**
  String get referralYourCode;

  /// No description provided for @referralCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get referralCopyCode;

  /// No description provided for @referralCopied.
  ///
  /// In en, this message translates to:
  /// **'Referral code copied.'**
  String get referralCopied;

  /// No description provided for @referralShare.
  ///
  /// In en, this message translates to:
  /// **'Share invite'**
  String get referralShare;

  /// No description provided for @referralShareText.
  ///
  /// In en, this message translates to:
  /// **'Join me on {appName}! Use my referral code {code} when you sign up.'**
  String referralShareText(String appName, String code);

  /// No description provided for @referralShareTextLink.
  ///
  /// In en, this message translates to:
  /// **'Join me on {appName}! Use my referral code {code} when you sign up. {link}'**
  String referralShareTextLink(String appName, String code, String link);

  /// No description provided for @referralTotal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No friends have joined yet} =1{1 friend has joined} other{{count} friends have joined}}'**
  String referralTotal(int count);

  /// No description provided for @referralApplyTitle.
  ///
  /// In en, this message translates to:
  /// **'Have a referral code?'**
  String get referralApplyTitle;

  /// No description provided for @referralApplyHint.
  ///
  /// In en, this message translates to:
  /// **'Enter a friend\'s code. You can only do this once.'**
  String get referralApplyHint;

  /// No description provided for @referralApplyField.
  ///
  /// In en, this message translates to:
  /// **'Referral code'**
  String get referralApplyField;

  /// No description provided for @referralApplyButton.
  ///
  /// In en, this message translates to:
  /// **'Apply code'**
  String get referralApplyButton;

  /// No description provided for @referralApplied.
  ///
  /// In en, this message translates to:
  /// **'Referral code applied.'**
  String get referralApplied;

  /// No description provided for @referralAlreadyApplied.
  ///
  /// In en, this message translates to:
  /// **'You joined with a referral code.'**
  String get referralAlreadyApplied;

  /// No description provided for @referralHistory.
  ///
  /// In en, this message translates to:
  /// **'Referral history'**
  String get referralHistory;

  /// No description provided for @referralHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'When friends join with your code, they will appear here.'**
  String get referralHistoryEmpty;

  /// No description provided for @referralStatusJoined.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get referralStatusJoined;

  /// No description provided for @referralJoinedOn.
  ///
  /// In en, this message translates to:
  /// **'Joined on {date}'**
  String referralJoinedOn(String date);

  /// No description provided for @referralFriend.
  ///
  /// In en, this message translates to:
  /// **'Friend {number}'**
  String referralFriend(int number);

  /// No description provided for @referralLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Your referral details could not be loaded.'**
  String get referralLoadFailed;

  /// No description provided for @referralPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'For privacy, friends are shown without names.'**
  String get referralPrivacyNote;

  /// No description provided for @subTitle.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get subTitle;

  /// No description provided for @subCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current subscription'**
  String get subCurrent;

  /// No description provided for @subNone.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have an active subscription.'**
  String get subNone;

  /// No description provided for @subActiveUntil.
  ///
  /// In en, this message translates to:
  /// **'{plan} · valid until {date}'**
  String subActiveUntil(String plan, String date);

  /// No description provided for @subCancelledUntil.
  ///
  /// In en, this message translates to:
  /// **'{plan} · cancelled, access until {date}'**
  String subCancelledUntil(String plan, String date);

  /// No description provided for @subStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get subStatusActive;

  /// No description provided for @subStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get subStatusCancelled;

  /// No description provided for @subStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get subStatusExpired;

  /// No description provided for @subExpiredNotice.
  ///
  /// In en, this message translates to:
  /// **'Your subscription has expired. Choose a plan to subscribe again.'**
  String get subExpiredNotice;

  /// No description provided for @subPlans.
  ///
  /// In en, this message translates to:
  /// **'Plans'**
  String get subPlans;

  /// No description provided for @subPlansEmpty.
  ///
  /// In en, this message translates to:
  /// **'No plans are available right now.'**
  String get subPlansEmpty;

  /// No description provided for @subPlansLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Plans could not be loaded.'**
  String get subPlansLoadFailed;

  /// No description provided for @subDurationDays.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day} other{{days} days}}'**
  String subDurationDays(int days);

  /// No description provided for @subPriceFor.
  ///
  /// In en, this message translates to:
  /// **'{price} for {duration}'**
  String subPriceFor(String price, String duration);

  /// No description provided for @subSubscribe.
  ///
  /// In en, this message translates to:
  /// **'Subscribe'**
  String get subSubscribe;

  /// No description provided for @subCurrentPlanBadge.
  ///
  /// In en, this message translates to:
  /// **'Your plan'**
  String get subCurrentPlanBadge;

  /// No description provided for @subNotInStore.
  ///
  /// In en, this message translates to:
  /// **'Not available on this device'**
  String get subNotInStore;

  /// No description provided for @subStoreUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The store is not available. Check that you are signed in to Google Play or the App Store and try again.'**
  String get subStoreUnavailable;

  /// No description provided for @subRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get subRestore;

  /// No description provided for @subRestoring.
  ///
  /// In en, this message translates to:
  /// **'Checking your purchases…'**
  String get subRestoring;

  /// No description provided for @subRestoreNone.
  ///
  /// In en, this message translates to:
  /// **'No purchases to restore.'**
  String get subRestoreNone;

  /// No description provided for @subRestoreDone.
  ///
  /// In en, this message translates to:
  /// **'Your purchases were checked.'**
  String get subRestoreDone;

  /// No description provided for @subVerifying.
  ///
  /// In en, this message translates to:
  /// **'Confirming your purchase with the store…'**
  String get subVerifying;

  /// No description provided for @subSuccess.
  ///
  /// In en, this message translates to:
  /// **'Thank you! Your subscription is active.'**
  String get subSuccess;

  /// No description provided for @subPending.
  ///
  /// In en, this message translates to:
  /// **'Your purchase is pending. We\'ll activate it once the store confirms payment.'**
  String get subPending;

  /// No description provided for @subCancelled.
  ///
  /// In en, this message translates to:
  /// **'Purchase cancelled.'**
  String get subCancelled;

  /// No description provided for @subFailed.
  ///
  /// In en, this message translates to:
  /// **'The purchase could not be completed.'**
  String get subFailed;

  /// No description provided for @subVerifyFailed.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm your purchase yet. If you were charged, tap Restore purchases or try again later.'**
  String get subVerifyFailed;

  /// No description provided for @subHistory.
  ///
  /// In en, this message translates to:
  /// **'Subscription history'**
  String get subHistory;

  /// No description provided for @subHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No subscriptions yet.'**
  String get subHistoryEmpty;

  /// No description provided for @subHistoryRange.
  ///
  /// In en, this message translates to:
  /// **'{start} – {end}'**
  String subHistoryRange(String start, String end);

  /// No description provided for @subManage.
  ///
  /// In en, this message translates to:
  /// **'Manage in the store'**
  String get subManage;

  /// No description provided for @subManageHint.
  ///
  /// In en, this message translates to:
  /// **'To cancel or change a subscription, use your Google Play or App Store subscription settings.'**
  String get subManageHint;

  /// No description provided for @subStoreLoadingPrices.
  ///
  /// In en, this message translates to:
  /// **'Prices come from the store and may differ by country.'**
  String get subStoreLoadingPrices;

  /// No description provided for @notifTitle.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifTitle;

  /// No description provided for @notifEmpty.
  ///
  /// In en, this message translates to:
  /// **'No notifications yet.'**
  String get notifEmpty;

  /// No description provided for @notifLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Notifications could not be loaded.'**
  String get notifLoadFailed;

  /// No description provided for @notifUnread.
  ///
  /// In en, this message translates to:
  /// **'{count} unread'**
  String notifUnread(int count);

  /// No description provided for @notifPushTitle.
  ///
  /// In en, this message translates to:
  /// **'Push notifications'**
  String get notifPushTitle;

  /// No description provided for @notifPushOn.
  ///
  /// In en, this message translates to:
  /// **'Notifications are on for this device.'**
  String get notifPushOn;

  /// No description provided for @notifPushOff.
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications to hear about new filters and offers.'**
  String get notifPushOff;

  /// No description provided for @notifPushDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked for this app. Enable them in Settings.'**
  String get notifPushDenied;

  /// No description provided for @notifPushNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Push notifications are not set up in this build.'**
  String get notifPushNotConfigured;

  /// No description provided for @notifPushFailed.
  ///
  /// In en, this message translates to:
  /// **'This device could not be registered for notifications. Please try again.'**
  String get notifPushFailed;

  /// No description provided for @notifEnable.
  ///
  /// In en, this message translates to:
  /// **'Turn on notifications'**
  String get notifEnable;

  /// No description provided for @supportTitle.
  ///
  /// In en, this message translates to:
  /// **'Help & Support'**
  String get supportTitle;

  /// No description provided for @supportIntro.
  ///
  /// In en, this message translates to:
  /// **'Need help? Get in touch and we\'ll get back to you.'**
  String get supportIntro;

  /// No description provided for @supportEmailUs.
  ///
  /// In en, this message translates to:
  /// **'Email us'**
  String get supportEmailUs;

  /// No description provided for @supportVisitSite.
  ///
  /// In en, this message translates to:
  /// **'Visit our support website'**
  String get supportVisitSite;

  /// No description provided for @supportContactInfo.
  ///
  /// In en, this message translates to:
  /// **'Contact information'**
  String get supportContactInfo;

  /// No description provided for @supportNotProvided.
  ///
  /// In en, this message translates to:
  /// **'Contact details have not been provided yet.'**
  String get supportNotProvided;

  /// No description provided for @supportCopyEmail.
  ///
  /// In en, this message translates to:
  /// **'Copy email address'**
  String get supportCopyEmail;

  /// No description provided for @supportEmailCopied.
  ///
  /// In en, this message translates to:
  /// **'Email address copied.'**
  String get supportEmailCopied;

  /// No description provided for @supportNoEmailApp.
  ///
  /// In en, this message translates to:
  /// **'No email app is available. You can write to us at {email}.'**
  String supportNoEmailApp(String email);

  /// No description provided for @supportEmailSubject.
  ///
  /// In en, this message translates to:
  /// **'{appName} support'**
  String supportEmailSubject(String appName);

  /// No description provided for @linkOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'The link could not be opened.'**
  String get linkOpenFailed;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About the app'**
  String get aboutTitle;

  /// No description provided for @aboutTagline.
  ///
  /// In en, this message translates to:
  /// **'Snapchat-style camera filters for your photos.'**
  String get aboutTagline;

  /// No description provided for @aboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String aboutVersion(String version);

  /// No description provided for @aboutCompany.
  ///
  /// In en, this message translates to:
  /// **'Developed by {company}'**
  String aboutCompany(String company);

  /// No description provided for @aboutEmailUs.
  ///
  /// In en, this message translates to:
  /// **'Email us'**
  String get aboutEmailUs;

  /// No description provided for @aboutVisitWebsite.
  ///
  /// In en, this message translates to:
  /// **'Visit our website'**
  String get aboutVisitWebsite;

  /// No description provided for @aboutFollowInstagram.
  ///
  /// In en, this message translates to:
  /// **'Follow us on Instagram'**
  String get aboutFollowInstagram;

  /// No description provided for @legalTermsTitle.
  ///
  /// In en, this message translates to:
  /// **'Terms & Conditions'**
  String get legalTermsTitle;

  /// No description provided for @legalPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get legalPrivacyTitle;

  /// No description provided for @legalPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'The {document} text will be published here once the final approved version is provided.'**
  String legalPlaceholder(String document);

  /// No description provided for @legalReadOnline.
  ///
  /// In en, this message translates to:
  /// **'Read online'**
  String get legalReadOnline;

  /// No description provided for @legalDocTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms & Conditions'**
  String get legalDocTerms;

  /// No description provided for @legalDocPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get legalDocPrivacy;

  /// No description provided for @notifView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get notifView;

  /// No description provided for @settingsMyProfile.
  ///
  /// In en, this message translates to:
  /// **'My profile'**
  String get settingsMyProfile;

  /// No description provided for @settingsSecurity.
  ///
  /// In en, this message translates to:
  /// **'Account security'**
  String get settingsSecurity;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsPrivacyAccount.
  ///
  /// In en, this message translates to:
  /// **'Privacy & account'**
  String get settingsPrivacyAccount;

  /// No description provided for @settingsAboutApp.
  ///
  /// In en, this message translates to:
  /// **'About the app'**
  String get settingsAboutApp;

  /// No description provided for @settingsNotificationSettings.
  ///
  /// In en, this message translates to:
  /// **'Notification settings'**
  String get settingsNotificationSettings;

  /// No description provided for @commonRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get commonRemove;

  /// No description provided for @commonSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get commonSave;

  /// No description provided for @profileEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get profileEmail;

  /// No description provided for @profilePhone.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get profilePhone;

  /// No description provided for @profilePhoneHint.
  ///
  /// In en, this message translates to:
  /// **'Optional, e.g. +91 98765 43210'**
  String get profilePhoneHint;

  /// No description provided for @profileDob.
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get profileDob;

  /// No description provided for @profileDobHint.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get profileDobHint;

  /// No description provided for @profileDobPick.
  ///
  /// In en, this message translates to:
  /// **'Choose a date'**
  String get profileDobPick;

  /// No description provided for @profileDobClear.
  ///
  /// In en, this message translates to:
  /// **'Clear date'**
  String get profileDobClear;

  /// No description provided for @profileChangeEmail.
  ///
  /// In en, this message translates to:
  /// **'Change email'**
  String get profileChangeEmail;

  /// No description provided for @profilePersonalDetails.
  ///
  /// In en, this message translates to:
  /// **'Personal details'**
  String get profilePersonalDetails;

  /// No description provided for @profilePhotoAdd.
  ///
  /// In en, this message translates to:
  /// **'Add photo'**
  String get profilePhotoAdd;

  /// No description provided for @profilePhotoChange.
  ///
  /// In en, this message translates to:
  /// **'Change photo'**
  String get profilePhotoChange;

  /// No description provided for @profilePhotoRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get profilePhotoRemove;

  /// No description provided for @profilePhotoGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get profilePhotoGallery;

  /// No description provided for @profilePhotoCamera.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get profilePhotoCamera;

  /// No description provided for @profilePhotoUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile photo updated.'**
  String get profilePhotoUpdated;

  /// No description provided for @profilePhotoRemoved.
  ///
  /// In en, this message translates to:
  /// **'Profile photo removed.'**
  String get profilePhotoRemoved;

  /// No description provided for @profilePhotoRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove your profile photo?'**
  String get profilePhotoRemoveTitle;

  /// No description provided for @profilePhotoAccess.
  ///
  /// In en, this message translates to:
  /// **'Allow camera or photo access in Settings to choose a picture.'**
  String get profilePhotoAccess;

  /// No description provided for @validationPhoneInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid phone number.'**
  String get validationPhoneInvalid;

  /// No description provided for @securityTitle.
  ///
  /// In en, this message translates to:
  /// **'Account security'**
  String get securityTitle;

  /// No description provided for @securityChangePassword.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get securityChangePassword;

  /// No description provided for @securityChangePasswordSub.
  ///
  /// In en, this message translates to:
  /// **'Choose a new password for your account.'**
  String get securityChangePasswordSub;

  /// No description provided for @securityChangeEmail.
  ///
  /// In en, this message translates to:
  /// **'Change email'**
  String get securityChangeEmail;

  /// No description provided for @securityChangeEmailSub.
  ///
  /// In en, this message translates to:
  /// **'Your current email: {email}'**
  String securityChangeEmailSub(String email);

  /// No description provided for @securityCurrentPassword.
  ///
  /// In en, this message translates to:
  /// **'Current password'**
  String get securityCurrentPassword;

  /// No description provided for @securityNewPassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get securityNewPassword;

  /// No description provided for @securityConfirmNewPassword.
  ///
  /// In en, this message translates to:
  /// **'Confirm new password'**
  String get securityConfirmNewPassword;

  /// No description provided for @securityUpdatePassword.
  ///
  /// In en, this message translates to:
  /// **'Update password'**
  String get securityUpdatePassword;

  /// No description provided for @securityPasswordChanged.
  ///
  /// In en, this message translates to:
  /// **'Your password was changed.'**
  String get securityPasswordChanged;

  /// No description provided for @securityCurrentPasswordWrong.
  ///
  /// In en, this message translates to:
  /// **'The current password is not correct.'**
  String get securityCurrentPasswordWrong;

  /// No description provided for @securityNewEmail.
  ///
  /// In en, this message translates to:
  /// **'New email address'**
  String get securityNewEmail;

  /// No description provided for @securityEmailInfo.
  ///
  /// In en, this message translates to:
  /// **'We send a confirmation link to the new address, and to your current one. Your email changes only after you open the link.'**
  String get securityEmailInfo;

  /// No description provided for @securityConfirmItsYou.
  ///
  /// In en, this message translates to:
  /// **'Enter your password to confirm it is you.'**
  String get securityConfirmItsYou;

  /// No description provided for @securitySendLink.
  ///
  /// In en, this message translates to:
  /// **'Send confirmation link'**
  String get securitySendLink;

  /// No description provided for @securityEmailRequested.
  ///
  /// In en, this message translates to:
  /// **'Check your inbox: we sent a confirmation link to {email}. Your email changes after you confirm.'**
  String securityEmailRequested(String email);

  /// No description provided for @validationEmailSame.
  ///
  /// In en, this message translates to:
  /// **'That is already your email address.'**
  String get validationEmailSame;

  /// No description provided for @appearanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearanceTitle;

  /// No description provided for @appearanceLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceLight;

  /// No description provided for @appearanceDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get appearanceDark;

  /// No description provided for @appearanceSystem.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get appearanceSystem;

  /// No description provided for @appearanceSystemHint.
  ///
  /// In en, this message translates to:
  /// **'Follows your device\'s light or dark setting.'**
  String get appearanceSystemHint;

  /// No description provided for @appearanceSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Appearance changed on this device. It could not be saved to your account.'**
  String get appearanceSyncFailed;

  /// No description provided for @notifSettingsPush.
  ///
  /// In en, this message translates to:
  /// **'Push notifications'**
  String get notifSettingsPush;

  /// No description provided for @notifSettingsPushSub.
  ///
  /// In en, this message translates to:
  /// **'Get messages about new filters and offers on your phone.'**
  String get notifSettingsPushSub;

  /// No description provided for @notifSettingsPushOffHint.
  ///
  /// In en, this message translates to:
  /// **'With this off, messages still appear in your notification inbox.'**
  String get notifSettingsPushOffHint;

  /// No description provided for @notifSettingsThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get notifSettingsThisDevice;

  /// No description provided for @notifSettingsInbox.
  ///
  /// In en, this message translates to:
  /// **'Notification inbox'**
  String get notifSettingsInbox;

  /// No description provided for @notifSettingsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Your notification settings could not be loaded.'**
  String get notifSettingsLoadFailed;

  /// No description provided for @privacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy & account'**
  String get privacyTitle;

  /// No description provided for @privacyDataHeading.
  ///
  /// In en, this message translates to:
  /// **'Your information'**
  String get privacyDataHeading;

  /// No description provided for @privacyDataBody.
  ///
  /// In en, this message translates to:
  /// **'{appName} stores your account details (name, email, optional phone number and date of birth, profile photo), your language and appearance choices, subscriptions and referrals. Photos you take with filters stay on your device.'**
  String privacyDataBody(String appName);

  /// No description provided for @privacyAdChoices.
  ///
  /// In en, this message translates to:
  /// **'Ad privacy choices'**
  String get privacyAdChoices;

  /// No description provided for @privacyAdChoicesSub.
  ///
  /// In en, this message translates to:
  /// **'Review how ads are personalised for you.'**
  String get privacyAdChoicesSub;

  /// No description provided for @privacyDeleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get privacyDeleteAccount;

  /// No description provided for @privacyDeleteAccountSub.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete your account and its data.'**
  String get privacyDeleteAccountSub;

  /// No description provided for @deleteWarnTitle.
  ///
  /// In en, this message translates to:
  /// **'This cannot be undone'**
  String get deleteWarnTitle;

  /// No description provided for @deleteWarnBody.
  ///
  /// In en, this message translates to:
  /// **'Deleting your account permanently removes your profile, photo, preferences, referrals, subscription records and notifications from {appName}.'**
  String deleteWarnBody(String appName);

  /// No description provided for @deleteSubscriptionWarning.
  ///
  /// In en, this message translates to:
  /// **'You have an active subscription. Deleting your account does not cancel billing. Cancel it in Google Play or the App Store first, or you may still be charged.'**
  String get deleteSubscriptionWarning;

  /// No description provided for @deleteEnterPassword.
  ///
  /// In en, this message translates to:
  /// **'Enter your password to confirm'**
  String get deleteEnterPassword;

  /// No description provided for @deleteUnderstand.
  ///
  /// In en, this message translates to:
  /// **'I understand my account will be deleted permanently.'**
  String get deleteUnderstand;

  /// No description provided for @deleteButton.
  ///
  /// In en, this message translates to:
  /// **'Delete my account permanently'**
  String get deleteButton;

  /// No description provided for @deleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get deleteConfirmTitle;

  /// No description provided for @deleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This is your last chance to cancel.'**
  String get deleteConfirmBody;

  /// No description provided for @noticeAccountDeleted.
  ///
  /// In en, this message translates to:
  /// **'Your account has been deleted.'**
  String get noticeAccountDeleted;

  /// No description provided for @errorSamePassword.
  ///
  /// In en, this message translates to:
  /// **'Choose a password different from your current one.'**
  String get errorSamePassword;

  /// No description provided for @errorReauthNeeded.
  ///
  /// In en, this message translates to:
  /// **'Please log in again to make this change.'**
  String get errorReauthNeeded;

  /// No description provided for @errorWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'That password is not correct.'**
  String get errorWrongPassword;

  /// No description provided for @errorAdminCannotDelete.
  ///
  /// In en, this message translates to:
  /// **'Administrator accounts cannot be deleted here. Ask another administrator to change your role first.'**
  String get errorAdminCannotDelete;

  /// No description provided for @errorPhotoUpload.
  ///
  /// In en, this message translates to:
  /// **'The photo could not be uploaded. Please try again.'**
  String get errorPhotoUpload;

  /// No description provided for @onboardingSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get onboardingSkip;

  /// No description provided for @onboardingBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get onboardingBack;

  /// No description provided for @onboardingNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get onboardingNext;

  /// No description provided for @onboardingGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get onboardingGetStarted;

  /// No description provided for @onboardingStartExploring.
  ///
  /// In en, this message translates to:
  /// **'Start Exploring'**
  String get onboardingStartExploring;

  /// No description provided for @onboardingPageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {current} of {total}'**
  String onboardingPageOf(int current, int total);

  /// No description provided for @onboardingTitle1.
  ///
  /// In en, this message translates to:
  /// **'Find Your *New Look*'**
  String get onboardingTitle1;

  /// No description provided for @onboardingSubtitle1.
  ///
  /// In en, this message translates to:
  /// **'Try amazing hairstyles and beard styles with AI filters.'**
  String get onboardingSubtitle1;

  /// No description provided for @onboardingTitle2.
  ///
  /// In en, this message translates to:
  /// **'Your Hair.\n*Your Style.*'**
  String get onboardingTitle2;

  /// No description provided for @onboardingSubtitle2.
  ///
  /// In en, this message translates to:
  /// **'Explore 100+ hairstyle options from classic cuts to modern trends.'**
  String get onboardingSubtitle2;

  /// No description provided for @onboardingTitle3.
  ///
  /// In en, this message translates to:
  /// **'Complete Your *Look*.'**
  String get onboardingTitle3;

  /// No description provided for @onboardingSubtitle3.
  ///
  /// In en, this message translates to:
  /// **'Try different beard styles and find the perfect match for your face.'**
  String get onboardingSubtitle3;

  /// No description provided for @onboardingTitle4.
  ///
  /// In en, this message translates to:
  /// **'See It. *Try It.* Love It.'**
  String get onboardingTitle4;

  /// No description provided for @onboardingSubtitle4.
  ///
  /// In en, this message translates to:
  /// **'Use your camera to preview hairstyles and beard looks in real time.'**
  String get onboardingSubtitle4;

  /// No description provided for @authTagline.
  ///
  /// In en, this message translates to:
  /// **'Find Your New Look'**
  String get authTagline;

  /// No description provided for @authSignUpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Get started and explore new styles'**
  String get authSignUpSubtitle;

  /// No description provided for @settingsSecuritySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Password and email'**
  String get settingsSecuritySubtitle;

  /// No description provided for @settingsNotificationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage alerts & updates'**
  String get settingsNotificationsSubtitle;

  /// No description provided for @settingsSubscriptionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage your plan'**
  String get settingsSubscriptionSubtitle;

  /// No description provided for @settingsReferralSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Invite friends & earn rewards'**
  String get settingsReferralSubtitle;

  /// No description provided for @settingsPrivacySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Data, privacy and account control'**
  String get settingsPrivacySubtitle;

  /// No description provided for @settingsHelpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Get help or contact us'**
  String get settingsHelpSubtitle;

  /// No description provided for @settingsAboutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'App version, terms & more'**
  String get settingsAboutSubtitle;

  /// No description provided for @homeNavHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeNavHome;

  /// No description provided for @homeNavExplore.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get homeNavExplore;

  /// No description provided for @homeHairStyles.
  ///
  /// In en, this message translates to:
  /// **'Hair Styles'**
  String get homeHairStyles;

  /// No description provided for @homeBeardStyles.
  ///
  /// In en, this message translates to:
  /// **'Beard Styles'**
  String get homeBeardStyles;

  /// No description provided for @homeFaceFilters.
  ///
  /// In en, this message translates to:
  /// **'Face Filters'**
  String get homeFaceFilters;

  /// No description provided for @homeCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get homeCategories;

  /// No description provided for @homeExploreFilters.
  ///
  /// In en, this message translates to:
  /// **'Explore Filters'**
  String get homeExploreFilters;

  /// No description provided for @homeTrending.
  ///
  /// In en, this message translates to:
  /// **'Trending Looks'**
  String get homeTrending;

  /// No description provided for @homePopular.
  ///
  /// In en, this message translates to:
  /// **'Popular Collections'**
  String get homePopular;

  /// No description provided for @homeSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See All'**
  String get homeSeeAll;

  /// No description provided for @homeLooksCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Look} other{{count} Looks}}'**
  String homeLooksCount(int count);

  /// No description provided for @homeTryNow.
  ///
  /// In en, this message translates to:
  /// **'Try Your Look Now'**
  String get homeTryNow;

  /// No description provided for @homeAddFavourite.
  ///
  /// In en, this message translates to:
  /// **'Add to favourites'**
  String get homeAddFavourite;

  /// No description provided for @homeRemoveFavourite.
  ///
  /// In en, this message translates to:
  /// **'Remove from favourites'**
  String get homeRemoveFavourite;

  /// No description provided for @homeSectionLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load looks right now.'**
  String get homeSectionLoadFailed;

  /// No description provided for @homeNoLooks.
  ///
  /// In en, this message translates to:
  /// **'No looks available yet.'**
  String get homeNoLooks;

  /// No description provided for @exploreTitle.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get exploreTitle;

  /// No description provided for @exploreChip3dAr.
  ///
  /// In en, this message translates to:
  /// **'3D AR'**
  String get exploreChip3dAr;

  /// No description provided for @exploreChipLegacy2d.
  ///
  /// In en, this message translates to:
  /// **'Legacy 2D Filters'**
  String get exploreChipLegacy2d;

  /// No description provided for @cameraNoticeCustomUnavailable.
  ///
  /// In en, this message translates to:
  /// **'3D hairstyles and beards are not available on this device.'**
  String get cameraNoticeCustomUnavailable;

  /// Settings tile: the 3D hairstyle/beard models stored on the device
  ///
  /// In en, this message translates to:
  /// **'3D filter storage'**
  String get settingsCustomModelsTitle;

  /// No description provided for @settingsCustomModelsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing saved yet} =1{1 filter saved, {size}} other{{count} filters saved, {size}}}'**
  String settingsCustomModelsSubtitle(int count, String size);

  /// No description provided for @settingsCustomModelsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear saved 3D filters'**
  String get settingsCustomModelsClear;

  /// No description provided for @settingsCustomModelsClearBody.
  ///
  /// In en, this message translates to:
  /// **'This frees the space they use. They are saved again automatically when needed. Your photos, account and settings are not touched.'**
  String get settingsCustomModelsClearBody;

  /// No description provided for @settingsCustomModelsCleared.
  ///
  /// In en, this message translates to:
  /// **'Saved 3D filters cleared.'**
  String get settingsCustomModelsCleared;

  /// No description provided for @customFilterBundled.
  ///
  /// In en, this message translates to:
  /// **'Included'**
  String get customFilterBundled;

  /// No description provided for @connTitle.
  ///
  /// In en, this message translates to:
  /// **'No internet connection'**
  String get connTitle;

  /// No description provided for @connBodyStart.
  ///
  /// In en, this message translates to:
  /// **'New Looks needs an active internet connection to work. Check your Wi-Fi or mobile data, then try again.'**
  String get connBodyStart;

  /// No description provided for @connBodyUnreachable.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t reach New Looks. Check that your Wi-Fi or mobile data is working, then try again.'**
  String get connBodyUnreachable;

  /// No description provided for @connTitleLost.
  ///
  /// In en, this message translates to:
  /// **'Connection lost'**
  String get connTitleLost;

  /// No description provided for @connBodyLost.
  ///
  /// In en, this message translates to:
  /// **'Your connection dropped. Your session and your place in the app are safe: New Looks continues automatically as soon as you are back online.'**
  String get connBodyLost;

  /// No description provided for @connRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get connRetry;

  /// No description provided for @connChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking connection…'**
  String get connChecking;

  /// No description provided for @connAutoNote.
  ///
  /// In en, this message translates to:
  /// **'We keep checking in the background.'**
  String get connAutoNote;

  /// No description provided for @settingsCustomModelsExplain.
  ///
  /// In en, this message translates to:
  /// **'3D hairstyles and beards are saved here automatically while you are online, so they open faster. New Looks always needs an internet connection: saved filters do not work offline.'**
  String get settingsCustomModelsExplain;

  /// No description provided for @lookPreviewButton.
  ///
  /// In en, this message translates to:
  /// **'Preview Complete Look'**
  String get lookPreviewButton;

  /// No description provided for @lookTitle.
  ///
  /// In en, this message translates to:
  /// **'Complete Look'**
  String get lookTitle;

  /// No description provided for @lookIntro.
  ///
  /// In en, this message translates to:
  /// **'Mix one hairstyle, one beard and one moustache. They are shown together on your face.'**
  String get lookIntro;

  /// No description provided for @lookIntroPhoto.
  ///
  /// In en, this message translates to:
  /// **'Mix one hairstyle, one beard and one moustache. They are shown together on this photo.'**
  String get lookIntroPhoto;

  /// No description provided for @lookSlotHair.
  ///
  /// In en, this message translates to:
  /// **'Hairstyle'**
  String get lookSlotHair;

  /// No description provided for @lookSlotBeard.
  ///
  /// In en, this message translates to:
  /// **'Beard'**
  String get lookSlotBeard;

  /// No description provided for @lookSlotMoustache.
  ///
  /// In en, this message translates to:
  /// **'Moustache'**
  String get lookSlotMoustache;

  /// No description provided for @lookNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get lookNone;

  /// No description provided for @lookEmptySlot.
  ///
  /// In en, this message translates to:
  /// **'Nothing selected'**
  String get lookEmptySlot;

  /// No description provided for @lookRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String lookRemove(String name);

  /// No description provided for @lookResetAll.
  ///
  /// In en, this message translates to:
  /// **'Reset all'**
  String get lookResetAll;

  /// No description provided for @lookClose.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get lookClose;

  /// No description provided for @lookIncludedIn.
  ///
  /// In en, this message translates to:
  /// **'Already included in {name}'**
  String lookIncludedIn(String name);

  /// No description provided for @lookNoStyles.
  ///
  /// In en, this message translates to:
  /// **'No styles available yet.'**
  String get lookNoStyles;

  /// No description provided for @lookMoustacheReplaced.
  ///
  /// In en, this message translates to:
  /// **'{beard} already has a moustache, so {moustache} was removed.'**
  String lookMoustacheReplaced(String beard, String moustache);

  /// No description provided for @lookBeardHasMoustache.
  ///
  /// In en, this message translates to:
  /// **'{beard} already has a moustache. Remove it or pick a chin-only beard to add {moustache}.'**
  String lookBeardHasMoustache(String beard, String moustache);

  /// No description provided for @chipMoustaches.
  ///
  /// In en, this message translates to:
  /// **'Moustaches'**
  String get chipMoustaches;

  /// No description provided for @galleryTryTitle.
  ///
  /// In en, this message translates to:
  /// **'Try looks on this photo'**
  String get galleryTryTitle;

  /// No description provided for @galleryTryIntro.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo from your gallery, then try hairstyles, beards and moustaches on it. Your original photo is never changed.'**
  String get galleryTryIntro;

  /// No description provided for @galleryTryButton.
  ///
  /// In en, this message translates to:
  /// **'Try hairstyles & beards'**
  String get galleryTryButton;

  /// No description provided for @galleryTryNote.
  ///
  /// In en, this message translates to:
  /// **'This is a still-photo preview: New Looks finds the face in your photo once and fits the 3D styles to it. Unlike the live camera, it does not follow movement.'**
  String get galleryTryNote;

  /// No description provided for @galleryTryCapturedNote.
  ///
  /// In en, this message translates to:
  /// **'Photos you take with New Looks stay in your \"New Looks\" album. Open Photos to see them.'**
  String get galleryTryCapturedNote;

  /// No description provided for @galleryTryUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Trying looks on a photo is not available on this device yet. You can still choose and view photos, and use the live camera.'**
  String get galleryTryUnavailable;

  /// No description provided for @galleryTryNoFace.
  ///
  /// In en, this message translates to:
  /// **'We could not find a clear face in this photo. Try a photo where the face is front-facing and well lit.'**
  String get galleryTryNoFace;

  /// No description provided for @galleryTryFailed.
  ///
  /// In en, this message translates to:
  /// **'This photo could not be prepared. Try a different one.'**
  String get galleryTryFailed;

  /// No description provided for @galleryTryFinding.
  ///
  /// In en, this message translates to:
  /// **'Finding the face…'**
  String get galleryTryFinding;

  /// No description provided for @galleryTrySave.
  ///
  /// In en, this message translates to:
  /// **'Save preview'**
  String get galleryTrySave;

  /// No description provided for @galleryTryChange.
  ///
  /// In en, this message translates to:
  /// **'Change photo'**
  String get galleryTryChange;

  /// No description provided for @galleryTrySaved.
  ///
  /// In en, this message translates to:
  /// **'Preview saved to your photos.'**
  String get galleryTrySaved;

  /// No description provided for @galleryTrySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The preview could not be saved.'**
  String get galleryTrySaveFailed;

  /// No description provided for @galleryTryStillBadge.
  ///
  /// In en, this message translates to:
  /// **'Still photo'**
  String get galleryTryStillBadge;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'hi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
