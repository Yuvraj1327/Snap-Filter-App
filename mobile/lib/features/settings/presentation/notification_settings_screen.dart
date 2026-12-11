import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/state_views.dart';
import '../../../theme/app_spacing.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../application/preferences_controller.dart';

/// What the account does with notifications, plus the state of this device. The inbox
/// itself lives on its own screen.
class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool enabled) async {
    final l10n = context.l10n;
    try {
      await ref.read(userPreferencesProvider.notifier).setPushEnabled(enabled);
    } on AppException catch (e) {
      if (context.mounted) AppMessages.error(context, errorText(l10n, e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final prefs = ref.watch(userPreferencesProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsNotificationSettings)),
      body: prefs.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorState(
          message: e is AppException ? errorText(l10n, e) : l10n.notifSettingsLoadFailed,
          onRetry: () => ref.invalidate(userPreferencesProvider),
        ),
        data: (value) => ListView(
          padding: AppSpacing.screenPadding,
          children: [
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    key: const Key('push-preference'),
                    secondary: const Icon(Icons.notifications_active_outlined),
                    title: Text(l10n.notifSettingsPush),
                    subtitle: Text(l10n.notifSettingsPushSub),
                    value: value.pushEnabled,
                    onChanged: (v) => _toggle(context, ref, v),
                  ),
                  if (!value.pushEnabled)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
                      child: Text(l10n.notifSettingsPushOffHint,
                          key: const Key('push-off-hint'),
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(
                  left: AppSpacing.sm, top: AppSpacing.lg, bottom: AppSpacing.sm),
              child: Text(l10n.notifSettingsThisDevice,
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: Theme.of(context).colorScheme.primary)),
            ),
            const PushStatusCard(),
            const SizedBox(height: AppSpacing.md),
            Card(
              child: ListTile(
                key: const Key('open-inbox'),
                leading: const Icon(Icons.inbox_outlined),
                title: Text(l10n.notifSettingsInbox),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.notifications),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
