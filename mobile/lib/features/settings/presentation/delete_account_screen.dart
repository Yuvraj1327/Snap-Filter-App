import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_constants.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/form_scaffold.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/validators.dart';
import '../../subscription/application/subscription_providers.dart';

/// Permanent account deletion. Needs the password and an explicit confirmation, and warns that
/// store billing is not cancelled by deleting the account.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _understood = false;
  bool _busy = false;
  AppException? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || !_understood || !(_formKey.currentState?.validate() ?? false)) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.deleteConfirmTitle),
        content: Text(l10n.deleteConfirmBody),
        actions: [
          TextButton(
            key: const Key('delete-cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            key: const Key('delete-confirm'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(96, 44),
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.privacyDeleteAccount),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // On success the session ends and the router shows the login screen.
      await ref.read(authControllerProvider.notifier).deleteAccount(password: _password.text);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final subscribed = ref.watch(subscriptionStatusProvider).asData?.value.isSubscribed ?? false;

    return FormScaffold(
      appBar: AppBar(title: Text(l10n.privacyDeleteAccount)),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              MessageBanner(message: errorText(l10n, _error!)),
              const SizedBox(height: AppSpacing.md),
            ],
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.warning_amber_rounded, color: theme.colorScheme.onErrorContainer),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(l10n.deleteWarnTitle,
                            style: theme.textTheme.titleMedium
                                ?.copyWith(color: theme.colorScheme.onErrorContainer)),
                      ),
                    ]),
                    const SizedBox(height: AppSpacing.sm),
                    Text(l10n.deleteWarnBody(AppConstants.appName),
                        style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                  ],
                ),
              ),
            ),
            if (subscribed) ...[
              const SizedBox(height: AppSpacing.md),
              MessageBanner(key: const Key('delete-subscription-warning'), message: l10n.deleteSubscriptionWarning),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(l10n.deleteEnterPassword, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _password,
              label: l10n.authPassword,
              prefixIcon: Icons.lock_outline,
              obscure: true,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              validator: (v) => validationText(l10n, Validators.requiredPassword(v)),
              onSubmitted: (_) => _delete(),
              enabled: !_busy,
            ),
            CheckboxListTile(
              key: const Key('delete-understand'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _understood,
              title: Text(l10n.deleteUnderstand),
              onChanged: _busy ? null : (v) => setState(() => _understood = v ?? false),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              key: const Key('delete-account-button'),
              style: FilledButton.styleFrom(
                backgroundColor: theme.colorScheme.error,
                foregroundColor: theme.colorScheme.onError,
              ),
              onPressed: (_understood && !_busy) ? _delete : null,
              child: _busy
                  ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(l10n.deleteButton),
            ),
          ],
        ),
      ),
    );
  }
}
