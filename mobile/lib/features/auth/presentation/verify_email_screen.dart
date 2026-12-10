import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/providers/providers.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/form_scaffold.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';

/// Shown after sign-up when Supabase requires email confirmation. Always gives
/// the user a way forward: resend the email, or go back to log in once verified.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key, this.email});

  final String? email;

  /// Minimum gap between resend requests (Supabase also rate-limits emails).
  static const resendCooldown = Duration(seconds: 60);

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  bool _sending = false;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _resend() async {
    final email = widget.email;
    if (email == null || _sending || _cooldown > 0) return;
    setState(() => _sending = true);
    try {
      await ref.read(authControllerProvider.notifier).resendVerification(email);
      if (!mounted) return;
      AppMessages.success(context, context.l10n.authVerificationSent);
      _startCooldown();
    } on AppException catch (e) {
      if (mounted) AppMessages.error(context, errorText(context.l10n, e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _startCooldown() {
    setState(() => _cooldown = VerifyEmailScreen.resendCooldown.inSeconds);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _cooldown <= 1) {
        t.cancel();
        if (mounted) setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown -= 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final email = widget.email;
    return FormScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.mark_email_unread_outlined,
              size: 72, color: theme.colorScheme.primary),
          const SizedBox(height: AppSpacing.lg),
          Text(l10n.authVerifyTitle,
              style: theme.textTheme.headlineMedium,
              textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.md),
          Text(
            email == null ? l10n.authVerifyBody : l10n.authVerifyBodyEmail(email),
            style: theme.textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            l10n.authVerifySpamHint,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: l10n.authVerifiedLogIn,
            onPressed: () => context.go(AppRoutes.login),
          ),
          if (email != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: _cooldown > 0
                  ? l10n.authResendCooldown(_cooldown)
                  : l10n.authResendVerification,
              style: AppButtonStyle.secondary,
              loading: _sending,
              onPressed: _cooldown > 0 ? null : _resend,
            ),
          ],
        ],
      ),
    );
  }
}
