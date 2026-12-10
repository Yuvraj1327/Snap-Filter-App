import 'package:flutter/material.dart';

enum AppButtonStyle { primary, secondary }

/// Full-width button with a built-in loading state. While [loading] it is
/// disabled so double-submits are impossible.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.style = AppButtonStyle.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final AppButtonStyle style;

  @override
  Widget build(BuildContext context) {
    final child = loading
        ? const SizedBox(
            height: 22,
            width: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          )
        : Text(label);
    final handler = loading ? null : onPressed;
    return switch (style) {
      AppButtonStyle.primary =>
        FilledButton(onPressed: handler, child: child),
      AppButtonStyle.secondary =>
        OutlinedButton(onPressed: handler, child: child),
    };
  }
}
