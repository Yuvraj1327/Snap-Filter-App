import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_constants.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../core/services/share_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/state_views.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/validators.dart';
import '../application/referral_providers.dart';
import '../data/referral_models.dart';

/// Invite link for [code], or null when no link base is configured.
String? referralLink(String base, String code) {
  final b = base.trim();
  if (b.isEmpty || code.isEmpty) return null;
  final sep = b.contains('?') ? '&' : '?';
  return '$b${sep}code=${Uri.encodeQueryComponent(code)}';
}

class ReferralScreen extends ConsumerStatefulWidget {
  const ReferralScreen({super.key});

  @override
  ConsumerState<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends ConsumerState<ReferralScreen> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  bool _applying = false;
  AppException? _applyError;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) AppMessages.success(context, context.l10n.referralCopied);
  }

  Future<void> _share(String code) async {
    final l10n = context.l10n;
    final link = referralLink(ref.read(appConfigProvider).referralLinkBase, code);
    final text = link == null
        ? l10n.referralShareText(AppConstants.appName, code)
        : l10n.referralShareTextLink(AppConstants.appName, code, link);
    try {
      await ref.read(shareServiceProvider).shareText(text);
    } on Object {
      if (mounted) AppMessages.error(context, l10n.linkOpenFailed);
    }
  }

  Future<void> _apply() async {
    if (_applying || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _applying = true;
      _applyError = null;
    });
    try {
      await ref.read(referralRepositoryProvider).apply(_code.text);
      if (!mounted) return;
      _code.clear();
      ref.invalidate(referralInfoProvider);
      AppMessages.success(context, context.l10n.referralApplied);
    } on AppException catch (e) {
      if (mounted) setState(() => _applyError = e);
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final info = ref.watch(referralInfoProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.referralTitle)),
      body: info.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorState(
          message: e is AppException ? errorText(l10n, e) : l10n.referralLoadFailed,
          onRetry: () => ref.invalidate(referralInfoProvider),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(referralInfoProvider);
            ref.invalidate(referralHistoryProvider);
            await ref.read(referralInfoProvider.future);
          },
          child: ListView(
            padding: AppSpacing.screenPadding,
            children: [
              _CodeCard(
                info: data,
                onCopy: () => _copy(data.referralCode),
                onShare: () => _share(data.referralCode),
              ),
              const SizedBox(height: AppSpacing.lg),
              _applySection(data),
              const SizedBox(height: AppSpacing.lg),
              _HistorySection(total: data.totalReferred),
            ],
          ),
        ),
      ),
    );
  }

  Widget _applySection(ReferralInfo info) {
    final theme = Theme.of(context);
    if (info.wasReferred) {
      return Card(
        child: ListTile(
          key: const Key('referral-already-applied'),
          leading: const Icon(Icons.check_circle_outline),
          title: Text(context.l10n.referralAlreadyApplied),
        ),
      );
    }
    final t = context.l10n;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.referralApplyTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(t.referralApplyHint,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: AppSpacing.md),
              if (_applyError != null) ...[
                MessageBanner(message: errorText(t, _applyError!)),
                const SizedBox(height: AppSpacing.md),
              ],
              AppTextField(
                controller: _code,
                label: t.referralApplyField,
                prefixIcon: Icons.card_giftcard_outlined,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                validator: (v) => validationText(t, Validators.referralCode(v)),
                onSubmitted: (_) => _apply(),
                enabled: !_applying,
              ),
              const SizedBox(height: AppSpacing.md),
              AppButton(label: t.referralApplyButton, loading: _applying, onPressed: _apply),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.info, required this.onCopy, required this.onShare});

  final ReferralInfo info;
  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.referralYourCode,
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
            const SizedBox(height: AppSpacing.sm),
            SelectableText(
              info.referralCode,
              key: const Key('referral-code'),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineMedium?.copyWith(letterSpacing: 2),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.referralTotal(info.totalReferred),
                textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: l10n.referralCopyCode,
                    style: AppButtonStyle.secondary,
                    onPressed: onCopy,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: AppButton(label: l10n.referralShare, onPressed: onShare)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HistorySection extends ConsumerWidget {
  const _HistorySection({required this.total});

  final int total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final history = ref.watch(referralHistoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: AppSpacing.sm, bottom: AppSpacing.sm),
          child: Text(l10n.referralHistory,
              style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
        ),
        history.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.md),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Card(
            child: ListTile(
              title: Text(e is AppException ? errorText(l10n, e) : l10n.referralLoadFailed),
              trailing: TextButton(
                onPressed: () => ref.invalidate(referralHistoryProvider),
                child: Text(l10n.commonTryAgain),
              ),
            ),
          ),
          data: (items) => items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Text(l10n.referralHistoryEmpty,
                      key: const Key('referral-history-empty'),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                )
              : Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < items.length; i++)
                        _HistoryTile(entry: items[i], number: items.length - i),
                    ],
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Text(l10n.referralPrivacyNote,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
      ],
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.entry, required this.number});

  final ReferralEntry entry;
  final int number;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final when = entry.createdAt?.toLocal();
    return ListTile(
      leading: const Icon(Icons.person_add_alt_1_outlined),
      title: Text(l10n.referralFriend(number)),
      subtitle: when == null
          ? null
          : Text(l10n.referralJoinedOn(MaterialLocalizations.of(context).formatMediumDate(when))),
      trailing: Chip(label: Text(l10n.referralStatusJoined)),
    );
  }
}
