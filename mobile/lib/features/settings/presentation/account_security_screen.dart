import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../routing/app_routes.dart';
import '../../../theme/app_spacing.dart';

/// Entry point for changing the password and the sign-in email.
class AccountSecurityScreen extends ConsumerWidget {
  const AccountSecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final email = ref.watch(authControllerProvider.select((s) => s.profile?.email)) ?? '';

    return Scaffold(
      appBar: AppBar(title: Text(l10n.securityTitle)),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  key: const Key('security-password'),
                  leading: const Icon(Icons.password_outlined),
                  title: Text(l10n.securityChangePassword),
                  subtitle: Text(l10n.securityChangePasswordSub),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.changePassword),
                ),
                ListTile(
                  key: const Key('security-email'),
                  leading: const Icon(Icons.alternate_email),
                  title: Text(l10n.securityChangeEmail),
                  subtitle: Text(l10n.securityChangeEmailSub(email)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.changeEmail),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
