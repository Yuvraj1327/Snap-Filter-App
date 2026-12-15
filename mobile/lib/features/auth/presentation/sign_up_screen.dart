import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/providers/providers.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/validators.dart';
import '../application/auth_state.dart';
import 'widgets/auth_controls.dart';
import 'widgets/auth_scaffold.dart';
import 'widgets/auth_theme.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  AppException? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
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
      final outcome = await ref.read(authControllerProvider.notifier).signUp(
            email: _email.text,
            password: _password.text,
            fullName: _name.text,
          );
      if (!mounted) return;
      if (outcome == SignUpOutcome.emailVerificationRequired) {
        context.go(AppRoutes.verifyEmail, extra: _email.text.trim());
      }
      // SignUpOutcome.signedIn: the router moves to Home by itself.
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens Google in the browser; a new Google account is created on the first sign-in.
  Future<void> _google() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).signInWithGoogle();
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return AuthScaffold(
      onBack: () => context.go(AppRoutes.login),
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Centred, like the design.
              Text(l10n.authCreateAccount, style: theme.textTheme.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text(l10n.authSignUpSubtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(color: AuthPalette.body),
                  textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.lg),
              if (_error != null) ...[
                MessageBanner(message: errorText(l10n, _error!)),
                const SizedBox(height: AppSpacing.md),
              ],
              AppTextField(
                controller: _name,
                label: l10n.authFullName,
                prefixIcon: Icons.person_outline,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                validator: (v) => validationText(l10n, Validators.fullName(v)),
                enabled: !_busy,
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _email,
                label: l10n.authEmail,
                prefixIcon: Icons.mail_outline,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                validator: (v) => validationText(l10n, Validators.email(v)),
                enabled: !_busy,
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _password,
                label: l10n.authPassword,
                prefixIcon: Icons.lock_outline,
                obscure: true,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                validator: (v) => validationText(l10n, Validators.newPassword(v)),
                enabled: !_busy,
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _confirm,
                label: l10n.authConfirmPassword,
                prefixIcon: Icons.lock_outline,
                obscure: true,
                textInputAction: TextInputAction.done,
                validator: (v) =>
                    validationText(l10n, Validators.confirmPassword(() => _password.text)(v)),
                onSubmitted: (_) => _submit(),
                enabled: !_busy,
              ),
              const SizedBox(height: AppSpacing.lg),
              AuthButton(label: l10n.authSignUp, loading: _busy, onPressed: _submit),
              const SizedBox(height: AppSpacing.md),
              AuthOrDivider(label: l10n.authOr),
              const SizedBox(height: AppSpacing.md),
              GoogleButton(label: l10n.authContinueWithGoogle, onPressed: _google, loading: _busy),
              const SizedBox(height: AppSpacing.md),
              AuthSwitchRow(
                prompt: l10n.authHaveAccount,
                action: l10n.authLogIn,
                onPressed: _busy ? null : () => context.go(AppRoutes.login),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
