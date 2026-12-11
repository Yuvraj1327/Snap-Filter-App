import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/form_scaffold.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/validators.dart';

/// Starts an email change. It asks for the password, then Supabase emails a confirmation link;
/// the address on the account changes only after the link is opened.
class ChangeEmailScreen extends ConsumerStatefulWidget {
  const ChangeEmailScreen({super.key});

  @override
  ConsumerState<ChangeEmailScreen> createState() => _ChangeEmailScreenState();
}

class _ChangeEmailScreenState extends ConsumerState<ChangeEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  AppException? _error;
  String? _sentTo;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String? get _currentEmail => ref.read(authControllerProvider).profile?.email;

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final target = _email.text.trim();
    setState(() {
      _busy = true;
      _error = null;
      _sentTo = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .requestEmailChange(newEmail: target, password: _password.text);
      if (!mounted) return;
      _password.clear();
      setState(() => _sentTo = target);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = _error == null
        ? null
        : (_error!.code == 'invalid_credentials'
            ? l10n.securityCurrentPasswordWrong
            : errorText(l10n, _error!));

    return FormScaffold(
      appBar: AppBar(title: Text(l10n.securityChangeEmail)),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ...[
              MessageBanner(message: error),
              const SizedBox(height: AppSpacing.md),
            ],
            if (_sentTo != null) ...[
              MessageBanner(
                key: const Key('email-change-sent'),
                message: l10n.securityEmailRequested(_sentTo!),
                isError: false,
              ),
              const SizedBox(height: AppSpacing.md),
            ] else ...[
              Text(l10n.securityEmailInfo, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: AppSpacing.md),
            ],
            AppTextField(
              controller: _email,
              label: l10n.securityNewEmail,
              prefixIcon: Icons.alternate_email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              validator: (v) => validationText(l10n, Validators.newEmail(() => _currentEmail)(v)),
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _password,
              label: l10n.authPassword,
              prefixIcon: Icons.lock_outline,
              obscure: true,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              validator: (v) => validationText(l10n, Validators.requiredPassword(v)),
              onSubmitted: (_) => _submit(),
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.securityConfirmItsYou, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.lg),
            AppButton(label: l10n.securitySendLink, loading: _busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
