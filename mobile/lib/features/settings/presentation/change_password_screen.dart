import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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

/// Changes the password. The current one is checked first (wrong one: nothing changes), and
/// Supabase itself also requires it for the change.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  AppException? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .changePassword(currentPassword: _current.text, newPassword: _new.text);
      if (!mounted) return;
      AppMessages.success(context, context.l10n.securityPasswordChanged);
      context.pop();
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // The login error says "email or password"; here only the current password can be wrong.
    final error = _error == null
        ? null
        : (_error!.code == 'invalid_credentials'
            ? l10n.securityCurrentPasswordWrong
            : errorText(l10n, _error!));

    return FormScaffold(
      appBar: AppBar(title: Text(l10n.securityChangePassword)),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ...[
              MessageBanner(message: error),
              const SizedBox(height: AppSpacing.md),
            ],
            AppTextField(
              controller: _current,
              label: l10n.securityCurrentPassword,
              prefixIcon: Icons.lock_outline,
              obscure: true,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.next,
              validator: (v) => validationText(l10n, Validators.requiredPassword(v)),
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _new,
              label: l10n.securityNewPassword,
              prefixIcon: Icons.lock_reset,
              obscure: true,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              validator: (v) => validationText(l10n, Validators.newPassword(v)),
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _confirm,
              label: l10n.securityConfirmNewPassword,
              prefixIcon: Icons.lock_reset,
              obscure: true,
              textInputAction: TextInputAction.done,
              validator: (v) =>
                  validationText(l10n, Validators.confirmPassword(() => _new.text)(v)),
              onSubmitted: (_) => _submit(),
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(label: l10n.securityUpdatePassword, loading: _busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
