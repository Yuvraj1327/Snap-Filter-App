import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_constants.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/validators.dart';
import 'widgets/auth_controls.dart';
import 'widgets/auth_scaffold.dart';
import 'widgets/auth_theme.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  AppException? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // On success the router redirects to Home when the auth state changes.
      await ref
          .read(authControllerProvider.notifier)
          .signIn(email: _email.text, password: _password.text);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens Google in the browser; the session comes back through the app's deep link and the router
  /// then moves to Home.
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
    final notice = ref.watch(authControllerProvider.select((s) => s.notice));
    final theme = Theme.of(context);
    final l10n = context.l10n;

    return AuthScaffold(
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left-aligned, like the design: bold title, then a one-line subtitle.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(l10n.authWelcomeBack, style: theme.textTheme.headlineMedium),
                  const ExcludeSemantics(child: Text('👋', style: TextStyle(fontSize: 22))),
                ],
              ),
              const SizedBox(height: 6),
              Text(l10n.authLoginSubtitle(AppConstants.appName),
                  style: theme.textTheme.bodyMedium?.copyWith(color: AuthPalette.body)),
              const SizedBox(height: AppSpacing.lg),
              if (_error != null) ...[
                MessageBanner(message: errorText(l10n, _error!)),
                if (_error!.code == 'email_not_confirmed')
                  TextButton(
                    onPressed: () => context.go(AppRoutes.verifyEmail,
                        extra: _email.text.trim()),
                    child: Text(l10n.authResendVerification),
                  ),
                const SizedBox(height: AppSpacing.md),
              ] else if (notice != null) ...[
                MessageBanner(message: errorText(l10n, notice), isError: false),
                const SizedBox(height: AppSpacing.md),
              ],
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
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                validator: (v) => validationText(l10n, Validators.requiredPassword(v)),
                onSubmitted: (_) => _submit(),
                enabled: !_busy,
              ),
              const SizedBox(height: AppSpacing.lg),
              AuthButton(label: l10n.authLogIn, loading: _busy, onPressed: _submit),
              const SizedBox(height: AppSpacing.md),
              AuthOrDivider(label: l10n.authOr),
              const SizedBox(height: AppSpacing.md),
              GoogleButton(label: l10n.authContinueWithGoogle, onPressed: _google, loading: _busy),
              const SizedBox(height: AppSpacing.md),
              AuthSwitchRow(
                prompt: l10n.authNoAccount,
                action: l10n.authSignUp,
                onPressed: _busy ? null : () => context.go(AppRoutes.signUp),
              ),
              Center(
                child: TextButton.icon(
                  key: const Key('login-language'),
                  icon: const Icon(Icons.language),
                  label: Text(l10n.languageTitle),
                  onPressed: _busy ? null : () => context.push(AppRoutes.language),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
