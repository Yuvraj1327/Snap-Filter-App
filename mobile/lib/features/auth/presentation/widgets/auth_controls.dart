import 'package:flutter/material.dart';

import 'auth_theme.dart';

/// The big gradient pill under the form. It is still a [FilledButton] (so it keeps its disabled,
/// focus and accessibility behaviour); the gradient is painted behind it.
class AuthButton extends StatelessWidget {
  const AuthButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final enabled = !loading;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: enabled
              ? const [Color(0xFF3CB4FF), AuthPalette.accent, Color(0xFF0A5FD0)]
              : const [Color(0xFF9CC9F5), Color(0xFF8DBBEF)],
        ),
        borderRadius: BorderRadius.circular(40),
        boxShadow: enabled
            ? const [BoxShadow(color: Color(0x4D0A74E8), blurRadius: 16, offset: Offset(0, 6))]
            : null,
      ),
      child: FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
        ),
        child: loading
            ? const SizedBox(
                height: 22,
                width: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(label)),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded),
                ],
              ),
      ),
    );
  }
}

/// "Don't have an account? Sign up" with a thin line on each side.
class AuthSwitchRow extends StatelessWidget {
  const AuthSwitchRow({
    required this.prompt,
    required this.action,
    required this.onPressed,
    super.key,
  });

  final String prompt;
  final String action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    const line = Expanded(child: Divider(color: AuthPalette.fieldBorder, thickness: 1, height: 1));
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          line,
          // The words take the room they need (and wrap on very narrow screens); the lines share
          // whatever is left, keeping at least a short stub on each side.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: (constraints.maxWidth - 48).clamp(0, double.infinity)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(prompt, style: const TextStyle(fontSize: 14.5, color: AuthPalette.body)),
                  TextButton(
                    onPressed: onPressed,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 44),
                    ),
                    child: Text(action),
                  ),
                ],
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }
}
