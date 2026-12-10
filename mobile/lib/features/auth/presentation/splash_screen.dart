import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_constants.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/providers/providers.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../shared/widgets/form_scaffold.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../application/auth_state.dart';

/// Shown while the stored session is restored and verified against FastAPI.
/// If the API cannot be reached it offers Retry / Log out instead of hanging.
class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final config = ref.watch(appConfigProvider);
    final failed = auth.status == AuthStatus.bootstrapFailed;
    final l10n = context.l10n;

    return FormScaffold(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandMark(),
          const SizedBox(height: AppSpacing.md),
          Text(AppConstants.appName,
              style: Theme.of(context).textTheme.headlineMedium,
              textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xl),
          if (!config.isConfigured) ...[
            MessageBanner(
              message: l10n.splashConfigMissing(config.missingRequiredKeys.join(', ')),
            ),
          ] else if (failed) ...[
            MessageBanner(
              message: auth.error == null
                  ? l10n.splashServerUnreachable
                  : errorText(l10n, auth.error!),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: l10n.commonTryAgain,
              onPressed: () =>
                  ref.read(authControllerProvider.notifier).retryBootstrap(),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: l10n.authLogOut,
              style: AppButtonStyle.secondary,
              onPressed: () =>
                  ref.read(authControllerProvider.notifier).signOut(),
            ),
          ] else
            const CircularProgressIndicator(),
        ],
      ),
    );
  }
}
