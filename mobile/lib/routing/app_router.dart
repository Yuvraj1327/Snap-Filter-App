import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/providers/providers.dart';
import '../features/auth/application/auth_state.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/sign_up_screen.dart';
import '../features/auth/presentation/splash_screen.dart';
import '../features/auth/presentation/verify_email_screen.dart';
import '../features/camera/presentation/camera_screen.dart';
import '../features/custom_ar/face_tracking/face_tracking_debug_flag.dart';
import '../features/custom_ar/renderer/ar_renderer_debug_flag.dart';
import '../features/custom_ar/renderer/presentation/ar_renderer_debug_screen.dart';
import '../features/custom_ar/face_tracking/presentation/face_tracking_debug_screen.dart';
import '../features/filters/domain/explore_filter.dart';
import '../features/filters/presentation/explore_screen.dart';
import '../features/gallery/presentation/gallery_screen.dart';
import '../features/home/presentation/app_shell.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/profile/presentation/edit_profile_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/legal/presentation/legal_screen.dart';
import '../features/localization/presentation/language_screen.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/onboarding/application/onboarding_controller.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/referral/presentation/referral_screen.dart';
import '../features/subscription/presentation/subscription_screen.dart';
import '../features/support/presentation/about_screen.dart';
import '../features/support/presentation/support_screen.dart';
import '../features/settings/presentation/account_security_screen.dart';
import '../features/settings/presentation/appearance_screen.dart';
import '../features/settings/presentation/change_email_screen.dart';
import '../features/settings/presentation/change_password_screen.dart';
import '../features/settings/presentation/delete_account_screen.dart';
import '../features/settings/presentation/notification_settings_screen.dart';
import '../features/settings/presentation/privacy_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import 'app_routes.dart';

/// Pure redirect rule, separated from GoRouter so it can be unit tested.
///
/// - While the session is being restored / verified: stay on the splash.
/// - Signed out: only login, sign-up and verify-email are reachable. On the very first launch
///   ([onboardingPending]) the onboarding comes first.
/// - Signed in: login / sign-up / splash / onboarding bounce to home.
String? authRedirect(AuthStatus status, String location, {bool onboardingPending = false}) {
  final path = Uri.parse(location).path;
  switch (status) {
    case AuthStatus.initializing:
    case AuthStatus.bootstrapFailed:
      return path == AppRoutes.splash ? null : AppRoutes.splash;
    case AuthStatus.unauthenticated:
      if (onboardingPending) return path == AppRoutes.onboarding ? null : AppRoutes.onboarding;
      if (path == AppRoutes.onboarding) return AppRoutes.login;
      return (AppRoutes.public.contains(path) || AppRoutes.shared.contains(path))
          ? null
          : AppRoutes.login;
    case AuthStatus.authenticated:
      return (path == AppRoutes.splash ||
              path == AppRoutes.onboarding ||
              AppRoutes.public.contains(path))
          ? AppRoutes.home
          : null;
  }
}

/// Router wired to the auth state: any change re-evaluates the redirect, so
/// logout and session expiry always land on the login screen.
final routerProvider = Provider<GoRouter>((ref) {
  final status = ValueNotifier<AuthStatus>(ref.read(authControllerProvider).status);
  ref.listen<AuthState>(authControllerProvider, (_, next) => status.value = next.status);
  ref.onDispose(status.dispose);

  // True until the first-launch onboarding is finished or skipped.
  final onboardingPending = ValueNotifier<bool>(!ref.read(onboardingControllerProvider));
  ref.listen<bool>(onboardingControllerProvider, (_, completed) => onboardingPending.value = !completed);
  ref.onDispose(onboardingPending.dispose);

  final rootKey = GlobalKey<NavigatorState>();
  final shellKey = GlobalKey<NavigatorState>();

  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: AppRoutes.splash,
    refreshListenable: Listenable.merge([status, onboardingPending]),
    redirect: (context, state) => authRedirect(
      status.value,
      state.uri.toString(),
      onboardingPending: onboardingPending.value,
    ),
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: AppRoutes.onboarding, builder: (_, _) => const OnboardingScreen()),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginScreen()),
      GoRoute(path: AppRoutes.signUp, builder: (_, _) => const SignUpScreen()),
      GoRoute(
        path: AppRoutes.verifyEmail,
        builder: (_, state) => VerifyEmailScreen(email: state.extra as String?),
      ),
      // The camera is full screen: it opens on the root navigator, above the shell and its bar.
      GoRoute(
        path: AppRoutes.camera,
        parentNavigatorKey: rootKey,
        builder: (_, state) => CameraScreen(tryOn: state.extra is TryOnRequest ? state.extra as TryOnRequest : null),
      ),
      // Development-only face-tracking view: exists only in builds made with --dart-define=FACE_TRACKING_DEBUG=true.
      if (faceTrackingDebugEnabled)
        GoRoute(
          path: AppRoutes.faceTrackingDebug,
          parentNavigatorKey: rootKey,
          builder: (_, _) => const FaceTrackingDebugScreen(),
        ),
      // Development-only 3D renderer validation: exists only in builds made with --dart-define=AR_RENDERER_DEBUG=true.
      if (arRendererDebugEnabled)
        GoRoute(
          path: AppRoutes.arRendererDebug,
          parentNavigatorKey: rootKey,
          builder: (_, _) => const ArRendererDebugScreen(),
        ),
      // Every signed-in page lives in the shell, so the bottom bar stays while pages change.
      ShellRoute(
        navigatorKey: shellKey,
        builder: (_, state, child) => AppShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
          GoRoute(
            path: AppRoutes.profile,
            builder: (_, _) => const ProfileScreen(),
            routes: [
              GoRoute(path: 'edit', builder: (_, _) => const EditProfileScreen()),
            ],
          ),
          GoRoute(path: AppRoutes.gallery, builder: (_, _) => const GalleryScreen()),
          GoRoute(
            path: AppRoutes.explore,
            builder: (_, state) => ExploreScreen(initialCategoryId: state.uri.queryParameters['category']),
          ),
          GoRoute(
            path: AppRoutes.settings,
            builder: (_, _) => const SettingsScreen(),
            routes: [
              GoRoute(
                path: 'security',
                builder: (_, _) => const AccountSecurityScreen(),
                routes: [
                  GoRoute(path: 'password', builder: (_, _) => const ChangePasswordScreen()),
                  GoRoute(path: 'email', builder: (_, _) => const ChangeEmailScreen()),
                ],
              ),
              GoRoute(path: 'appearance', builder: (_, _) => const AppearanceScreen()),
              GoRoute(path: 'notifications', builder: (_, _) => const NotificationSettingsScreen()),
              GoRoute(
                path: 'privacy',
                builder: (_, _) => const PrivacyScreen(),
                routes: [
                  GoRoute(path: 'delete-account', builder: (_, _) => const DeleteAccountScreen()),
                ],
              ),
            ],
          ),
          GoRoute(path: AppRoutes.language, builder: (_, _) => const LanguageScreen()),
          GoRoute(path: AppRoutes.referral, builder: (_, _) => const ReferralScreen()),
          GoRoute(path: AppRoutes.subscription, builder: (_, _) => const SubscriptionScreen()),
          GoRoute(
            path: AppRoutes.notifications,
            builder: (_, state) => NotificationsScreen(openId: state.uri.queryParameters['id']),
          ),
          GoRoute(path: AppRoutes.support, builder: (_, _) => const SupportScreen()),
          GoRoute(path: AppRoutes.about, builder: (_, _) => const AboutScreen()),
          GoRoute(
            path: AppRoutes.terms,
            builder: (_, _) => const LegalScreen(document: LegalDocument.terms),
          ),
          GoRoute(
            path: AppRoutes.privacy,
            builder: (_, _) => const LegalScreen(document: LegalDocument.privacy),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
