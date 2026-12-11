import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../application/inbox_providers.dart';
import '../application/push_controller.dart';
import '../data/notification_models.dart';

/// Notification inbox plus the switch for push notifications on this device.
/// [openId] is the notification the user tapped in the system tray, if any:
/// it is marked as read on arrival.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key, this.openId});

  final String? openId;

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// Marked read in this session, shown immediately without waiting for a reload.
  final _readHere = <String>{};

  @override
  void initState() {
    super.initState();
    final id = widget.openId;
    if (id != null) Future.microtask(() => _markRead(id, quiet: true));
  }

  Future<void> _markRead(String id, {bool quiet = false}) async {
    if (_readHere.contains(id)) return;
    try {
      await ref.read(notificationRepositoryProvider).markRead(id);
      if (!mounted) return;
      setState(() => _readHere.add(id));
      ref.invalidate(inboxProvider);
    } on AppException catch (e) {
      // 404: not one of this account's notifications; nothing to mark.
      if (!quiet && mounted) AppMessages.error(context, errorText(context.l10n, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final inbox = ref.watch(inboxProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.notifTitle)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(inboxProvider);
          await ref.read(inboxProvider.future);
        },
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            const PushStatusCard(),
            const SizedBox(height: AppSpacing.md),
            inbox.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => ErrorStateInline(
                message: e is AppException ? errorText(l10n, e) : l10n.notifLoadFailed,
                onRetry: () => ref.invalidate(inboxProvider),
              ),
              data: (page) => _InboxList(page: page, readHere: _readHere, onOpen: _markRead),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact error + retry that fits inside a list.
class ErrorStateInline extends StatelessWidget {
  const ErrorStateInline({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: const Icon(Icons.cloud_off_outlined),
          title: Text(message),
          trailing: TextButton(onPressed: onRetry, child: Text(context.l10n.commonTryAgain)),
        ),
      );
}

class _InboxList extends StatelessWidget {
  const _InboxList({required this.page, required this.readHere, required this.onOpen});

  final InboxPage page;
  final Set<String> readHere;
  final Future<void> Function(String id) onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (page.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(l10n.notifEmpty,
            key: const Key('inbox-empty'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      );
    }
    final unread = page.items.where((i) => !i.isRead && !readHere.contains(i.id)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (unread > 0)
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.sm, bottom: AppSpacing.sm),
            child: Text(l10n.notifUnread(unread),
                key: const Key('inbox-unread'),
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
          ),
        Card(
          child: Column(
            children: [
              for (final item in page.items)
                _InboxTile(item: item, read: item.isRead || readHere.contains(item.id), onOpen: onOpen),
            ],
          ),
        ),
      ],
    );
  }
}

class _InboxTile extends StatelessWidget {
  const _InboxTile({required this.item, required this.read, required this.onOpen});

  final InboxItem item;
  final bool read;
  final Future<void> Function(String id) onOpen;

  @override
  Widget build(BuildContext context) {
    final when = item.createdAt?.toLocal();
    return ListTile(
      key: Key('inbox-${item.id}'),
      leading: Icon(read ? Icons.notifications_none : Icons.notifications_active,
          color: read ? null : Theme.of(context).colorScheme.primary),
      title: Text(item.title,
          style: TextStyle(fontWeight: read ? FontWeight.normal : FontWeight.w600)),
      subtitle: Text([
        item.body,
        if (when != null) MaterialLocalizations.of(context).formatMediumDate(when),
      ].join('\n')),
      isThreeLine: true,
      onTap: read ? null : () => onOpen(item.id),
    );
  }
}

/// This device's push status (turn on, blocked in system settings, ...). Also used by the
/// notification settings screen.
class PushStatusCard extends ConsumerWidget {
  const PushStatusCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final status = ref.watch(pushControllerProvider.select((s) => s.status));
    final controller = ref.read(pushControllerProvider.notifier);

    final (icon, text, action) = switch (status) {
      PushStatus.notConfigured => (Icons.notifications_off_outlined, l10n.notifPushNotConfigured, null),
      PushStatus.off => (
          Icons.notifications_none,
          l10n.notifPushOff,
          AppButton(
              key: const Key('push-enable'), label: l10n.notifEnable, onPressed: controller.enable),
        ),
      PushStatus.denied => (
          Icons.notifications_off_outlined,
          l10n.notifPushDenied,
          AppButton(
            key: const Key('push-open-settings'),
            label: l10n.commonOpenSettings,
            style: AppButtonStyle.secondary,
            onPressed: () => AppSettings.openAppSettings(type: AppSettingsType.notification),
          ),
        ),
      PushStatus.registering => (Icons.notifications_none, l10n.commonLoading, null),
      PushStatus.enabled => (Icons.notifications_active_outlined, l10n.notifPushOn, null),
      PushStatus.failed => (
          Icons.error_outline,
          l10n.notifPushFailed,
          AppButton(
              key: const Key('push-retry'), label: l10n.commonTryAgain, onPressed: controller.enable),
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(text, key: Key('push-status-${status.name}')),
                ),
              ],
            ),
            if (action != null) ...[const SizedBox(height: AppSpacing.md), action],
          ],
        ),
      ),
    );
  }
}
