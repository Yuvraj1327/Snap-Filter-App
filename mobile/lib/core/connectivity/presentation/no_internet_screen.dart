import 'package:flutter/material.dart';

import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../theme/app_spacing.dart';
import '../../l10n/l10n.dart';
import '../connectivity_models.dart';

/// Full-screen "No Internet Connection" page. New Looks has no offline mode, so this is the only thing the user sees while the
/// backend cannot be reached: a clear message, a Retry button, and a note that it also recovers by itself.
///
/// Two wordings: at start-up ("you need a connection to use New Looks") and when the connection drops while the app is in use
/// ("connection lost: your session is kept").
class NoInternetScreen extends StatelessWidget {
  const NoInternetScreen({super.key, required this.state, required this.onRetry});

  final ConnectivityState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final lost = state.wasOnline;
    final body = lost
        ? l10n.connBodyLost
        : (state.reason == ProbeResult.serverUnreachable ? l10n.connBodyUnreachable : l10n.connBodyStart);
    return Scaffold(
      key: const Key('no-internet-screen'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandMark(size: 72),
                  const SizedBox(height: AppSpacing.xl),
                  Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(color: theme.colorScheme.primaryContainer.withValues(alpha: 0.6), shape: BoxShape.circle),
                    child: Icon(Icons.wifi_off_rounded, size: 52, color: theme.colorScheme.primary),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      lost ? l10n.connTitleLost : l10n.connTitle,
                      key: const Key('no-internet-title'),
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(body, key: const Key('no-internet-body'), style: theme.textTheme.bodyLarge, textAlign: TextAlign.center),
                  const SizedBox(height: AppSpacing.xl),
                  AppButton(
                    key: const Key('no-internet-retry'),
                    label: state.retrying ? l10n.connChecking : l10n.connRetry,
                    loading: state.retrying,
                    onPressed: onRetry,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    l10n.connAutoNote,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
