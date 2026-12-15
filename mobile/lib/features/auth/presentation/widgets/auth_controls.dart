import 'dart:math' as math;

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
                  Text(prompt, style: const TextStyle(fontSize: 14, color: AuthPalette.body)),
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

/// "or" between two lines: separates the e-mail form from the other ways to continue.
class AuthOrDivider extends StatelessWidget {
  const AuthOrDivider({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    const line = Expanded(child: Divider(color: AuthPalette.fieldBorder, thickness: 1, height: 1));
    return Row(
      children: [
        line,
        // Flexible: with very large text the words wrap instead of overflowing.
        Flexible(
          flex: 4,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AuthPalette.body),
            ),
          ),
        ),
        line,
      ],
    );
  }
}

/// "Continue with Google": a white pill with the Google "G" and a thin outline.
class GoogleButton extends StatelessWidget {
  const GoogleButton({required this.label, required this.onPressed, this.loading = false, super.key});

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      key: const Key('google-button'),
      onPressed: loading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1F2A44),
        shape: const StadiumBorder(),
        side: const BorderSide(color: AuthPalette.fieldBorder, width: 1.2),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      child: loading
          ? const SizedBox(
              height: 22,
              width: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: AuthPalette.accent),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ExcludeSemantics(child: GoogleLogo(size: 22)),
                const SizedBox(width: 12),
                Flexible(child: Text(label, textAlign: TextAlign.center)),
              ],
            ),
    );
  }
}

/// The four-colour Google "G", drawn with arcs (no image file needed).
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({this.size = 22, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _GoogleLogoPainter());
}

class _GoogleLogoPainter extends CustomPainter {
  static const _blue = Color(0xFF4285F4);
  static const _red = Color(0xFFEA4335);
  static const _yellow = Color(0xFFFBBC05);
  static const _green = Color(0xFF34A853);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.2;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: (size.width - stroke) / 2);
    double rad(double deg) => deg * math.pi / 180;
    Paint paint(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;

    // Angles in degrees, from 3 o'clock, positive = clockwise; each arc is (start, sweep).
    canvas.drawArc(rect, rad(-45), rad(-105), false, paint(_red)); // top
    canvas.drawArc(rect, rad(-150), rad(-60), false, paint(_yellow)); // left
    canvas.drawArc(rect, rad(150), rad(-105), false, paint(_green)); // bottom
    canvas.drawArc(rect, rad(45), rad(-45), false, paint(_blue)); // lower right, up to the bar
    // The bar of the "G".
    canvas.drawRect(
      Rect.fromLTWH(center.dx, center.dy - stroke / 2, size.width / 2, stroke),
      Paint()..color = _blue,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
