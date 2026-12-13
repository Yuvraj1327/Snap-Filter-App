import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The blue "wave" look shared by the signed-in pages (Settings, Profile): colours that follow the
/// light/dark appearance, so dark mode keeps a normal dark page.
class WaveStyle {
  const WaveStyle._({
    required this.light,
    required this.navy,
    required this.accent,
    required this.body,
    required this.card,
    required this.cardBorder,
    required this.divider,
    required this.tint,
  });

  factory WaveStyle.of(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (Theme.of(context).brightness == Brightness.light) {
      return WaveStyle._(
        light: true,
        navy: const Color(0xFF0B1B4D),
        accent: const Color(0xFF0A74E8),
        body: const Color(0xFF4A5578),
        card: Colors.white.withValues(alpha: 0.78),
        cardBorder: Colors.white.withValues(alpha: 0.95),
        divider: const Color(0xFFD9E6F5),
        tint: const Color(0xFFE3EFFC),
      );
    }
    return WaveStyle._(
      light: false,
      navy: scheme.onSurface,
      accent: scheme.primary,
      body: scheme.onSurfaceVariant,
      card: scheme.surfaceContainer,
      cardBorder: scheme.outlineVariant.withValues(alpha: 0.4),
      divider: scheme.outlineVariant.withValues(alpha: 0.5),
      tint: scheme.primaryContainer.withValues(alpha: 0.5),
    );
  }

  final bool light;
  final Color navy;
  final Color accent;
  final Color body;
  final Color card;
  final Color cardBorder;
  final Color divider;

  /// Soft fill behind icons.
  final Color tint;
}

/// A page with a soft light-blue background (light mode) and a centred bold title. In dark mode it is a plain
/// page with the same structure.
class WavePage extends StatelessWidget {
  const WavePage({required this.title, required this.body, this.bottomNavigationBar, super.key});

  final String title;
  final Widget body;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    if (!style.light) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: body,
        bottomNavigationBar: bottomNavigationBar,
      );
    }
    final base = Theme.of(context);
    final themed = base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: style.accent,
        primaryContainer: const Color(0xFFD6E6FB),
        onPrimaryContainer: style.accent,
      ),
    );
    return Theme(
      data: themed,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // A plain soft light-blue-to-white background (no picture).
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFE9F3FE), Color(0xFFF7FAFF), Colors.white],
                  stops: [0, 0.4, 1],
                ),
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                foregroundColor: style.navy,
                centerTitle: true,
                title: Text(title),
              ),
              body: body,
              bottomNavigationBar: bottomNavigationBar,
            ),
          ],
        ),
      ),
    );
  }
}

/// A rounded, softly glowing card holding [children] (usually ListTiles) with a thin divider between
/// them. List tiles inside get the blue icons and bold navy titles of the design.
class GlassCard extends StatelessWidget {
  const GlassCard({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    final rows = <Widget>[
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) Divider(height: 1, thickness: 1, indent: 72, endIndent: 16, color: style.divider),
        children[i],
      ],
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: style.light
            ? const [BoxShadow(color: Color(0x1F0A74E8), blurRadius: 24, offset: Offset(0, 8))]
            : null,
      ),
      child: Material(
        color: style.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: style.cardBorder, width: 1.5),
        ),
        child: ListTileTheme(
          data: ListTileThemeData(
            iconColor: style.accent,
            minVerticalPadding: 10,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            textColor: style.navy,
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
    );
  }
}

/// A small rounded square with a blue icon, used as the leading of a row.
class TintedIcon extends StatelessWidget {
  const TintedIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(color: style.tint, borderRadius: BorderRadius.circular(14)),
      child: Icon(icon, color: style.accent, size: 24),
    );
  }
}

/// A section title: a small blue icon and bold blue text.
class SectionTitle extends StatelessWidget {
  const SectionTitle({required this.icon, required this.text, super.key});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Row(
        children: [
          Icon(icon, color: style.accent, size: 22),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: style.accent),
            ),
          ),
        ],
      ),
    );
  }
}

/// The big gradient pill (blue). It is still a [FilledButton], so focus, disabled state and
/// accessibility behave as usual; the gradient is painted behind it.
class GradientButton extends StatelessWidget {
  const GradientButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;

  /// Shows a small spinner instead of the icon and ignores taps.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: style.light
              ? const [Color(0xFF3CB4FF), Color(0xFF0A74E8), Color(0xFF0A5FD0)]
              : [style.accent, style.accent],
        ),
        borderRadius: BorderRadius.circular(40),
        boxShadow: style.light
            ? const [BoxShadow(color: Color(0x4D0A74E8), blurRadius: 16, offset: Offset(0, 6))]
            : null,
      ),
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: style.light ? Colors.white70 : null,
          foregroundColor: style.light ? Colors.white : Theme.of(context).colorScheme.onPrimary,
          shadowColor: Colors.transparent,
          elevation: 0,
          minimumSize: const Size.fromHeight(54),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading) ...[
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
              ),
              const SizedBox(width: 10),
            ] else if (icon != null) ...[
              Icon(icon, size: 22),
              const SizedBox(width: 10),
            ],
            Flexible(child: Text(label)),
          ],
        ),
      ),
    );
  }
}
