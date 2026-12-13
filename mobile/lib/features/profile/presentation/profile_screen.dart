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
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/state_views.dart';
import '../../../shared/widgets/wave_page.dart';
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
    final l10n = context.l10n;
    final style = WaveStyle.of(context);

    return WavePage(
      title: l10n.profileTitle,
      body: profile == null
          ? ErrorState(
              message: _error == null ? l10n.profileLoadFailed : errorText(l10n, _error!),
              onRetry: _refresh,
            )
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                children: [
                  if (_error != null) ...[
                    MessageBanner(message: errorText(l10n, _error!)),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  Center(child: _AvatarWithEdit(profile: profile)),
                  const SizedBox(height: AppSpacing.md),
                  Text(profile.displayName,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: style.navy),
                      textAlign: TextAlign.center),
                  if (profile.email != null)
                    Text(profile.email!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: style.body),
                        textAlign: TextAlign.center),
                  const SizedBox(height: AppSpacing.lg),
                  // Above the details so it stays reachable without scrolling on small phones.
                  GradientButton(
                    label: l10n.profileEdit,
                    icon: Icons.edit_outlined,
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

/// The avatar in a white ring with a small blue pencil badge that opens the editor.
class _AvatarWithEdit extends StatelessWidget {
  const _AvatarWithEdit({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: style.light ? Colors.white.withValues(alpha: 0.9) : null,
            boxShadow: style.light
                ? const [BoxShadow(color: Color(0x290A74E8), blurRadius: 18, offset: Offset(0, 6))]
                : null,
          ),
          child: ProfileAvatar(profile: profile, radius: 48),
        ),
        Positioned(
          right: 2,
          bottom: 2,
          child: Material(
            color: style.accent,
            shape: CircleBorder(side: BorderSide(color: Colors.white, width: 2.5)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => context.push(AppRoutes.editProfile),
              child: Tooltip(
                message: context.l10n.profileEdit,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.edit_outlined, size: 18, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final created = profile.createdAt?.toLocal();
    final chevron = Icon(Icons.chevron_right, color: style.navy);
    void edit() => context.push(AppRoutes.editProfile);

    return GlassCard(
      children: [
        ListTile(
          leading: const TintedIcon(Icons.person_outline),
          title: Text(l10n.profileFullName),
          subtitle: Text(profile.fullName?.trim().isNotEmpty == true
              ? profile.fullName!
              : l10n.commonNotSet),
          trailing: chevron,
          onTap: edit,
        ),
        ListTile(
          key: const Key('profile-email'),
          leading: const TintedIcon(Icons.mail_outline),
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
          leading: const TintedIcon(Icons.phone_outlined),
          title: Text(l10n.profilePhone),
          subtitle: Text(profile.phoneNumber?.isNotEmpty == true ? profile.phoneNumber! : l10n.commonNotSet),
          trailing: chevron,
          onTap: edit,
        ),
        ListTile(
          key: const Key('profile-dob'),
          leading: const TintedIcon(Icons.cake_outlined),
          title: Text(l10n.profileDob),
          subtitle: Text(profile.dateOfBirth == null
              ? l10n.commonNotSet
              : MaterialLocalizations.of(context).formatShortDate(profile.dateOfBirth!)),
          trailing: chevron,
          onTap: edit,
        ),
        ListTile(
          leading: const TintedIcon(Icons.language),
          title: Text(l10n.profileLanguage),
          subtitle: Text(languageForCode(profile.languageCode)?.nativeName ?? profile.languageCode),
          trailing: chevron,
          onTap: () => context.push(AppRoutes.language),
        ),
        if (profile.referralCode.isNotEmpty)
          ListTile(
            leading: const TintedIcon(Icons.card_giftcard_outlined),
            title: Text(l10n.profileReferralCode),
            subtitle: Text(profile.referralCode),
            trailing: Material(
              color: style.tint,
              borderRadius: BorderRadius.circular(14),
              child: IconButton(
                tooltip: l10n.profileCopyCode,
                icon: const Icon(Icons.copy),
                color: style.accent,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: profile.referralCode));
                  if (context.mounted) AppMessages.success(context, l10n.referralCopied);
                },
              ),
            ),
          ),
        if (created != null)
          ListTile(
            leading: const TintedIcon(Icons.event_outlined),
            title: Text(l10n.profileMemberSince),
            subtitle: Text(
                '${created.year}-${created.month.toString().padLeft(2, '0')}-${created.day.toString().padLeft(2, '0')}'),
          ),
      ],
    );
  }
}
