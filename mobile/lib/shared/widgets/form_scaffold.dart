import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';

/// Scrollable, width-constrained, keyboard-safe page body for forms. Keeps
/// layouts usable on small phones, with the keyboard open, and on tablets.
class FormScaffold extends StatelessWidget {
  const FormScaffold({super.key, required this.child, this.appBar});

  final Widget child;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
