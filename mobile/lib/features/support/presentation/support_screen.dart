import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_constants.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../core/services/link_launcher.dart';
import '../../../core/services/open_link.dart';
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/state_views.dart';
import '../../../theme/app_spacing.dart';

/// Help & Support. Contact details come from build configuration (SUPPORT_EMAIL,
/// SUPPORT_URL); an entry that is not configured is simply not offered.
class SupportScreen extends ConsumerWidget {
  const SupportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final config = ref.watch(appConfigProvider);
    final email = config.supportEmail.trim();
    final site = parseWebUrl(config.supportUrl);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.supportTitle)),
      body: (email.isEmpty && site == null)
          ? EmptyState(
              icon: Icons.support_agent_outlined,
              title: l10n.supportTitle,
              message: l10n.supportNotProvided,
            )
          : ListView(
              padding: AppSpacing.screenPadding,
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Text(l10n.supportIntro, style: Theme.of(context).textTheme.bodyLarge),
                ),
                Card(
                  child: Column(
                    children: [
                      if (email.isNotEmpty) ...[
                        ListTile(
                          key: const Key('support-email'),
                          leading: const Icon(Icons.mail_outline),
                          title: Text(l10n.supportEmailUs),
                          subtitle: Text(email),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openEmail(context, ref, email,
                              subject: l10n.supportEmailSubject(AppConstants.appName)),
                        ),
                        ListTile(
                          key: const Key('support-copy-email'),
                          leading: const Icon(Icons.copy),
                          title: Text(l10n.supportCopyEmail),
                          onTap: () async {
                            await Clipboard.setData(ClipboardData(text: email));
                            if (context.mounted) {
                              AppMessages.success(context, l10n.supportEmailCopied);
                            }
                          },
                        ),
                      ],
                      if (site != null)
                        ListTile(
                          key: const Key('support-site'),
                          leading: const Icon(Icons.language),
                          title: Text(l10n.supportVisitSite),
                          subtitle: Text(site.host),
                          trailing: const Icon(Icons.open_in_new),
                          onTap: () => openLink(context, ref, site),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
