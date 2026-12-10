import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';

import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../theme/app_spacing.dart';

/// Full-screen state shown when camera access is refused. Allow retries the
/// system prompt (it may not show again if the user chose "don't ask again"),
/// so Open settings is always offered too.
class CameraPermissionView extends StatelessWidget {
  const CameraPermissionView({
    super.key,
    required this.restricted,
    required this.onAllow,
    this.onOpenSettings,
  });

  final bool restricted;
  final VoidCallback onAllow;

  /// Defaults to the platform's app settings page.
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return _CenteredPanel(
      icon: restricted ? Icons.no_photography_outlined : Icons.camera_alt_outlined,
      title: restricted ? l10n.cameraRestrictedTitle : l10n.cameraAccessTitle,
      message: restricted ? l10n.cameraRestrictedBody : l10n.cameraAccessBody,
      children: [
        if (!restricted) ...[
          AppButton(label: l10n.cameraAllow, onPressed: onAllow),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppButton(
          label: l10n.commonOpenSettings,
          style: AppButtonStyle.secondary,
          onPressed: onOpenSettings ?? () => AppSettings.openAppSettings(),
        ),
        if (!restricted)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text(
              l10n.cameraPromptHint,
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

/// Camera could not start (in use, hardware error) or no camera exists.
class CameraErrorView extends StatelessWidget {
  const CameraErrorView({
    super.key,
    required this.onRetry,
    this.noCamera = false,
  });

  final VoidCallback onRetry;
  final bool noCamera;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _CenteredPanel(
      icon: noCamera ? Icons.videocam_off_outlined : Icons.error_outline,
      title: noCamera ? l10n.cameraNoneTitle : l10n.cameraUnavailableTitle,
      message: noCamera ? l10n.cameraNoneBody : l10n.cameraStartFailed,
      children: [
        if (!noCamera) AppButton(label: l10n.commonTryAgain, onPressed: onRetry),
      ],
    );
  }
}

class _CenteredPanel extends StatelessWidget {
  const _CenteredPanel({
    required this.icon,
    required this.title,
    required this.message,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 64, color: Colors.white),
              const SizedBox(height: AppSpacing.md),
              Text(title,
                  style: theme.textTheme.titleLarge?.copyWith(color: Colors.white),
                  textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.sm),
              Text(message,
                  style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
                  textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.lg),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}
