import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/providers/providers.dart';
import '../../../models/user_profile.dart';
import '../../localization/supported_languages.dart';
import 'profile_avatar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/state_views.dart';
import '../../../theme/app_spacing.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  AppException? _error;

  Future<void> _refresh() async {
    try {
      await ref.read(authControllerProvider.notifier).refreshProfile();
      if (mounted) setState(() => _error = null);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider.select((s) => s.profile));
    final theme = Theme.of(context);
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileTitle)),
      body: profile == null
          ? ErrorState(
              message: _error == null ? l10n.profileLoadFailed : errorText(l10n, _error!),
              onRetry: _refresh,
            )
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: AppSpacing.screenPadding,
                children: [
                  if (_error != null) ...[
                    MessageBanner(message: errorText(l10n, _error!)),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  Center(child: ProfileAvatar(profile: profile, radius: 44)),
                  const SizedBox(height: AppSpacing.md),
                  Text(profile.displayName,
                      style: theme.textTheme.headlineSmall,
                      textAlign: TextAlign.center),
                  if (profile.email != null)
                    Text(profile.email!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                        textAlign: TextAlign.center),
                  const SizedBox(height: AppSpacing.lg),
                  // Above the details so it stays reachable without scrolling on small phones.
                  AppButton(
                    label: l10n.profileEdit,
                    onPressed: () => context.push(AppRoutes.editProfile),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _DetailsCard(profile: profile),
                ],
              ),
            ),
    );
  }
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final created = profile.createdAt?.toLocal();
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(l10n.profileFullName),
            subtitle: Text(profile.fullName?.trim().isNotEmpty == true
                ? profile.fullName!
                : l10n.commonNotSet),
          ),
          ListTile(
            key: const Key('profile-email'),
            leading: const Icon(Icons.alternate_email),
            title: Text(l10n.profileEmail),
            subtitle: Text(profile.email?.isNotEmpty == true ? profile.email! : l10n.commonNotSet),
            trailing: TextButton(
              key: const Key('profile-change-email'),
              onPressed: () => context.push(AppRoutes.changeEmail),
              child: Text(l10n.profileChangeEmail),
            ),
          ),
          ListTile(
            key: const Key('profile-phone'),
            leading: const Icon(Icons.phone_outlined),
            title: Text(l10n.profilePhone),
            subtitle: Text(profile.phoneNumber?.isNotEmpty == true ? profile.phoneNumber! : l10n.commonNotSet),
          ),
          ListTile(
            key: const Key('profile-dob'),
            leading: const Icon(Icons.cake_outlined),
            title: Text(l10n.profileDob),
            subtitle: Text(profile.dateOfBirth == null
                ? l10n.commonNotSet
                : MaterialLocalizations.of(context).formatShortDate(profile.dateOfBirth!)),
          ),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(l10n.profileLanguage),
            subtitle: Text(languageForCode(profile.languageCode)?.nativeName ?? profile.languageCode),
          ),
          if (profile.referralCode.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.card_giftcard_outlined),
              title: Text(l10n.profileReferralCode),
              subtitle: Text(profile.referralCode),
              trailing: IconButton(
                tooltip: l10n.profileCopyCode,
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: profile.referralCode));
                  if (context.mounted) AppMessages.success(context, l10n.referralCopied);
                },
              ),
            ),
          if (created != null)
            ListTile(
              leading: const Icon(Icons.event_outlined),
              title: Text(l10n.profileMemberSince),
              subtitle: Text(
                  '${created.year}-${created.month.toString().padLeft(2, '0')}-${created.day.toString().padLeft(2, '0')}'),
            ),
        ],
      ),
    );
  }
}
