import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../routing/app_routes.dart';
import '../../../theme/app_spacing.dart';
import '../../ads/presentation/ad_banner.dart';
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

    Widget tile(IconData icon, String title, String route, {String? subtitle, Key? key}) =>
        ListTile(
          key: key,
          leading: Icon(icon),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(route),
        );

    Widget section(String title, List<Widget> children) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                  left: AppSpacing.sm, bottom: AppSpacing.sm, top: AppSpacing.md),
              child: Text(title,
                  style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
            ),
            Card(child: Column(children: children)),
          ],
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          section(l10n.settingsAccount, [
            ListTile(
              key: const Key('settings-profile'),
              leading: ProfileAvatar(profile: profile, radius: 22),
              title: Text(profile?.displayNameOrNull ?? l10n.settingsAccount),
              subtitle: Text(profile?.email?.isNotEmpty == true ? profile!.email! : l10n.settingsMyProfile),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(AppRoutes.profile),
            ),
            tile(Icons.lock_outline, l10n.settingsSecurity, AppRoutes.settingsSecurity,
                key: const Key('settings-security')),
          ]),
          section(l10n.settingsPreferences, [
            tile(Icons.brightness_6_outlined, l10n.settingsAppearance, AppRoutes.appearance,
                subtitle: appearanceName, key: const Key('settings-appearance')),
            tile(Icons.language, l10n.settingsLanguage, AppRoutes.language,
                subtitle: languageName, key: const Key('settings-language')),
            tile(Icons.notifications_none, l10n.settingsNotifications, AppRoutes.notificationSettings,
                key: const Key('settings-notifications')),
          ]),
          section(l10n.settingsMembership, [
            tile(Icons.workspace_premium_outlined, l10n.settingsSubscription, AppRoutes.subscription,
                key: const Key('settings-subscription')),
            tile(Icons.card_giftcard_outlined, l10n.settingsReferral, AppRoutes.referral,
                key: const Key('settings-referral')),
          ]),
          section(l10n.settingsHelpAbout, [
            tile(Icons.privacy_tip_outlined, l10n.settingsPrivacyAccount, AppRoutes.privacySettings,
                key: const Key('settings-privacy')),
            tile(Icons.help_outline, l10n.settingsHelp, AppRoutes.support,
                key: const Key('settings-help')),
            tile(Icons.info_outline, l10n.settingsAboutApp, AppRoutes.about,
                key: const Key('settings-about')),
          ]),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton.icon(
            key: const Key('settings-logout'),
            icon: const Icon(Icons.logout),
            label: Text(l10n.authLogOut),
            style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
            onPressed: () => _confirmLogout(context, ref),
          ),
        ],
      ),
      bottomNavigationBar: const AdBanner(),
    );
  }
}
