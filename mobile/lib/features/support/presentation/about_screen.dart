import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../constants/app_constants.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../core/services/link_launcher.dart';
import '../../../core/services/open_link.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../theme/app_spacing.dart';

/// Installed app version, e.g. `1.0.0 (1)`. Null if it cannot be read.
final appVersionProvider = FutureProvider<String?>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return info.buildNumber.isEmpty ? info.version : '${info.version} (${info.buildNumber})';
  } on Object {
    return null;
  }
});

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final config = ref.watch(appConfigProvider);
    final version = ref.watch(appVersionProvider).asData?.value;
    final email = config.supportEmail.trim();
    final website = parseWebUrl(config.websiteUrl);
    final instagram = parseWebUrl(config.instagramUrl);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.aboutTitle)),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          const Center(child: BrandMark(size: 72)),
          const SizedBox(height: AppSpacing.md),
          Text(AppConstants.appName,
              style: theme.textTheme.headlineMedium, textAlign: TextAlign.center),
          if (version != null)
            Text(l10n.aboutVersion(version),
                key: const Key('about-version'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.md),
          Text(l10n.aboutTagline, style: theme.textTheme.bodyLarge, textAlign: TextAlign.center),
          if (config.companyName.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.aboutCompany(config.companyName.trim()),
                key: const Key('about-company'),
                style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
          ],
          const SizedBox(height: AppSpacing.lg),
          Card(
            child: Column(
              children: [
                ListTile(
                  key: const Key('about-terms'),
                  leading: const Icon(Icons.description_outlined),
                  title: Text(l10n.settingsTerms),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.terms),
                ),
                ListTile(
                  key: const Key('about-privacy'),
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: Text(l10n.settingsPrivacy),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.privacy),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (email.isNotEmpty || website != null || instagram != null)
            Card(
              child: Column(
                children: [
                  if (email.isNotEmpty)
                    ListTile(
                      key: const Key('about-email'),
                      leading: const Icon(Icons.mail_outline),
                      title: Text(l10n.aboutEmailUs),
                      subtitle: Text(email),
                      onTap: () => openEmail(context, ref, email,
                          subject: l10n.supportEmailSubject(AppConstants.appName)),
                    ),
                  if (website != null)
                    ListTile(
                      key: const Key('about-website'),
                      leading: const Icon(Icons.language),
                      title: Text(l10n.aboutVisitWebsite),
                      subtitle: Text(website.host),
                      onTap: () => openLink(context, ref, website),
                    ),
                  if (instagram != null)
                    ListTile(
                      key: const Key('about-instagram'),
                      leading: const Icon(Icons.camera_alt_outlined),
                      title: Text(l10n.aboutFollowInstagram),
                      onTap: () => openLink(context, ref, instagram),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
