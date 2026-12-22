/// Named routes (paths). Add one constant per screen as features are implemented.
abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String signUp = '/signup';
  static const String verifyEmail = '/verify-email';
  static const String onboarding = '/onboarding';

  static const String home = '/home';
  static const String profile = '/profile';
  static const String editProfile = '/profile/edit';
  static const String settings = '/settings';
  static const String camera = '/camera';
  static const String gallery = '/gallery';
  static const String explore = '/explore';

  /// Development-only face-tracking view (registered only with --dart-define=FACE_TRACKING_DEBUG=true).
  static const String faceTrackingDebug = '/dev/face-tracking';
  static const String arRendererDebug = '/dev/ar-renderer';

  // Settings sub-screens (children of /settings).
  static const String settingsSecurity = '/settings/security';
  static const String changePassword = '/settings/security/password';
  static const String changeEmail = '/settings/security/email';
  static const String appearance = '/settings/appearance';
  static const String notificationSettings = '/settings/notifications';
  static const String privacySettings = '/settings/privacy';
  static const String deleteAccount = '/settings/privacy/delete-account';

  static const String language = '/language';
  static const String referral = '/referral';
  static const String subscription = '/subscription';
  static const String notifications = '/notifications';
  static const String support = '/support';
  static const String about = '/about';
  static const String terms = '/terms';
  static const String privacy = '/privacy';

  /// Routes only for signed-out users (a signed-in user is sent home).
  static const Set<String> public = {login, signUp, verifyEmail};

  /// Routes usable both signed out and signed in.
  static const Set<String> shared = {language};
}
