import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';

/// Floating success / error snackbars with consistent styling.
abstract final class AppMessages {
  static void success(BuildContext context, String message) =>
      _show(context, message, Icons.check_circle_outline, isError: false);

  static void error(BuildContext context, String message) =>
      _show(context, message, Icons.error_outline, isError: true);

  /// A neutral note ("this was changed for you"), neither a success nor a failure.
  static void info(BuildContext context, String message) =>
      _show(context, message, Icons.info_outline, isError: false);

  static void _show(BuildContext context, String message, IconData icon,
      {required bool isError}) {
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor:
              isError ? scheme.errorContainer : scheme.primaryContainer,
          content: Row(
            children: [
              Icon(icon,
                  color: isError
                      ? scheme.onErrorContainer
                      : scheme.onPrimaryContainer),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                      color: isError
                          ? scheme.onErrorContainer
                          : scheme.onPrimaryContainer),
                ),
              ),
            ],
          ),
        ),
      );
  }
}

/// Inline banner for form-level errors / notices (e.g. "session expired").
class MessageBanner extends StatelessWidget {
  const MessageBanner({super.key, required this.message, this.isError = true});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isError ? scheme.errorContainer : scheme.secondaryContainer;
    final fg = isError ? scheme.onErrorContainer : scheme.onSecondaryContainer;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(isError ? Icons.error_outline : Icons.info_outline, color: fg),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(message, style: TextStyle(color: fg))),
        ],
      ),
    );
  }
}
