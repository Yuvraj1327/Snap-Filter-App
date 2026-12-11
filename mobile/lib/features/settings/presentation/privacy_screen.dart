import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_constants.dart';
import '../../../core/l10n/l10n.dart';
import '../../../routing/app_routes.dart';
import '../../../theme/app_spacing.dart';
import '../../ads/application/ad_controller.dart';

/// Whether the ad privacy options entry is needed in this region (EEA/UK/some US states).
final adPrivacyOptionsRequiredProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.read(adServiceProvider).privacyOptionsRequired(),
);

/// What the app stores about the user, the ad privacy choices where the law needs them,
/// the privacy policy, and account deletion.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final adChoices = ref.watch(adPrivacyOptionsRequiredProvider).asData?.value ?? false;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.privacyTitle)),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.privacyDataHeading, style: theme.textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  Text(l10n.privacyDataBody(AppConstants.appName),
                      key: const Key('privacy-data-body')),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Column(
              children: [
                ListTile(
                  key: const Key('privacy-policy'),
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: Text(l10n.settingsPrivacy),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.privacy),
                ),
                if (adChoices)
                  ListTile(
                    key: const Key('privacy-ad-choices'),
                    leading: const Icon(Icons.ads_click_outlined),
                    title: Text(l10n.privacyAdChoices),
                    subtitle: Text(l10n.privacyAdChoicesSub),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => ref.read(adServiceProvider).showPrivacyOptions(),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: ListTile(
              key: const Key('privacy-delete-account'),
              leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
              title: Text(l10n.privacyDeleteAccount, style: TextStyle(color: theme.colorScheme.error)),
              subtitle: Text(l10n.privacyDeleteAccountSub),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(AppRoutes.deleteAccount),
            ),
          ),
        ],
      ),
    );
  }
}
