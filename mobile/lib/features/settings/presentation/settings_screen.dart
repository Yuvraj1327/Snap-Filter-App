import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/wave_page.dart';
import '../../../theme/app_spacing.dart';
import '../../ads/presentation/ad_banner.dart';
import '../../custom_ar/face_tracking/face_tracking_debug_flag.dart';
import '../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../custom_ar/renderer/ar_renderer_debug_flag.dart';
import '../../localization/application/locale_controller.dart';
import '../../localization/supported_languages.dart';
import '../../profile/presentation/profile_avatar.dart';
import '../application/theme_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.authLogoutTitle),
        content: Text(l10n.authLogoutBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.commonCancel)),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.authLogOut),
          ),
        ],
      ),
    );
    if (ok == true) {
      // The router sends the user to the login screen once the state clears.
      await ref.read(authControllerProvider.notifier).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(authControllerProvider.select((s) => s.profile));
    final locale = ref.watch(localeControllerProvider);
    final themeMode = ref.watch(themeControllerProvider);
    final theme = Theme.of(context);

    // The language shown is the one in effect: the chosen one, or the device's.
    final effective = languageForCode(locale?.languageCode ?? Localizations.localeOf(context).languageCode);
    final languageName = locale == null ? l10n.languageSystem : (effective?.nativeName ?? '');
    final appearanceName = switch (themeMode) {
      ThemeMode.light => l10n.appearanceLight,
      ThemeMode.dark => l10n.appearanceDark,
      ThemeMode.system => l10n.appearanceSystem,
    };

    final style = WaveStyle.of(context);

    Widget tile(IconData icon, String title, String route, {String? subtitle, Key? key}) =>
        ListTile(
          key: key,
          leading: Icon(icon, size: 28),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: Icon(Icons.chevron_right, color: style.navy),
          onTap: () => context.push(route),
        );

    Widget section(IconData icon, String title, List<Widget> children) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle(icon: icon, text: title),
            GlassCard(children: children),
          ],
        );

    return WavePage(
      title: l10n.settingsTitle,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          section(Icons.person_outline, l10n.settingsAccount, [
            ListTile(
              key: const Key('settings-profile'),
              leading: ProfileAvatar(profile: profile, radius: 24),
              title: Text(profile?.displayNameOrNull ?? l10n.settingsAccount),
              subtitle: Text(profile?.email?.isNotEmpty == true ? profile!.email! : l10n.settingsMyProfile),
              trailing: Icon(Icons.chevron_right, color: style.navy),
              onTap: () => context.push(AppRoutes.profile),
            ),
            tile(Icons.verified_user_outlined, l10n.settingsSecurity, AppRoutes.settingsSecurity,
                subtitle: l10n.settingsSecuritySubtitle, key: const Key('settings-security')),
          ]),
          section(Icons.settings, l10n.settingsPreferences, [
            tile(Icons.brightness_6_outlined, l10n.settingsAppearance, AppRoutes.appearance,
                subtitle: appearanceName, key: const Key('settings-appearance')),
            tile(Icons.language, l10n.settingsLanguage, AppRoutes.language,
                subtitle: languageName, key: const Key('settings-language')),
            tile(Icons.notifications_none, l10n.settingsNotifications, AppRoutes.notificationSettings,
                subtitle: l10n.settingsNotificationsSubtitle, key: const Key('settings-notifications')),
            const _DownloadedModelsTile(),
          ]),
          section(Icons.workspace_premium_outlined, l10n.settingsMembership, [
            tile(Icons.workspace_premium_outlined, l10n.settingsSubscription, AppRoutes.subscription,
                subtitle: l10n.settingsSubscriptionSubtitle, key: const Key('settings-subscription')),
            tile(Icons.group_add_outlined, l10n.settingsReferral, AppRoutes.referral,
                subtitle: l10n.settingsReferralSubtitle, key: const Key('settings-referral')),
          ]),
          section(Icons.info_outline, l10n.settingsHelpAbout, [
            tile(Icons.shield_outlined, l10n.settingsPrivacyAccount, AppRoutes.privacySettings,
                subtitle: l10n.settingsPrivacySubtitle, key: const Key('settings-privacy')),
            tile(Icons.support_agent_outlined, l10n.settingsHelp, AppRoutes.support,
                subtitle: l10n.settingsHelpSubtitle, key: const Key('settings-help')),
            tile(Icons.info_outline, l10n.settingsAboutApp, AppRoutes.about,
                subtitle: l10n.settingsAboutSubtitle, key: const Key('settings-about')),
          ]),
          // Development-only entries (builds made with --dart-define=FACE_TRACKING_DEBUG=true / AR_RENDERER_DEBUG=true); absent from production.
          if (faceTrackingDebugEnabled || arRendererDebugEnabled)
            section(Icons.bug_report_outlined, 'Developer', [
              if (faceTrackingDebugEnabled)
                tile(Icons.face_retouching_natural, 'Face tracking (dev)', AppRoutes.faceTrackingDebug,
                    subtitle: 'MediaPipe landmarks, pose and FPS', key: const Key('settings-face-tracking-debug')),
              if (arRendererDebugEnabled)
                tile(Icons.view_in_ar_outlined, '3D renderer (dev)', AppRoutes.arRendererDebug,
                    subtitle: 'Filament GLB models, transform, FPS', key: const Key('settings-ar-renderer-debug')),
            ]),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton.icon(
            key: const Key('settings-logout'),
            icon: const Icon(Icons.logout),
            label: Text(l10n.authLogOut),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              backgroundColor: style.light ? const Color(0xFFFFF1F1) : null,
              side: BorderSide(color: theme.colorScheme.error.withValues(alpha: 0.8)),
              shape: const StadiumBorder(),
            ),
            onPressed: () => _confirmLogout(context, ref),
          ),
        ],
      ),
      bottomNavigationBar: const AdBanner(),
    );
  }
}


/// Storage used by the 3D filters that are saved automatically while online (there is no manual download), with a way to clear them. Only the model files go: photos, account data and
/// settings are not stored there and are never touched.
class _DownloadedModelsTile extends ConsumerWidget {
  const _DownloadedModelsTile();

  static String _size(int bytes) => bytes < 1024 * 1024 ? '${(bytes / 1024).ceil()} KB' : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final stored = ref.watch(customArStoredProvider).value ?? (count: 0, bytes: 0);
    return ListTile(
      key: const Key('settings-3d-models'),
      leading: const Icon(Icons.view_in_ar_outlined, size: 28),
      title: Text(l10n.settingsCustomModelsTitle),
      isThreeLine: true,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.settingsCustomModelsSubtitle(stored.count, _size(stored.bytes)), key: const Key('settings-3d-models-size')),
          const SizedBox(height: 2),
          // Said plainly: the saved files make looks open faster; they never make the app work offline.
          Text(l10n.settingsCustomModelsExplain, key: const Key('settings-3d-models-explain')),
        ],
      ),
      trailing: stored.count == 0 ? null : const Icon(Icons.delete_outline),
      onTap: stored.count == 0
          ? null
          : () async {
              final messenger = ScaffoldMessenger.of(context);
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(l10n.settingsCustomModelsClear),
                  content: Text(l10n.settingsCustomModelsClearBody),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.commonCancel)),
                    FilledButton(
                      key: const Key('settings-3d-models-confirm'),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(l10n.settingsCustomModelsClear),
                    ),
                  ],
                ),
              );
              if (ok != true) return;
              await ref.read(customArModelStoreProvider).clear();
              ref.invalidate(customArStoredProvider);
              messenger.showSnackBar(SnackBar(content: Text(l10n.settingsCustomModelsCleared)));
            },
    );
  }
}
