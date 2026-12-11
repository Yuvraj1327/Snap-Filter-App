import 'package:flutter/material.dart';

import '../../constants/app_constants.dart';
import '../../theme/app_branding.dart';

/// App mark: the New Looks logo ([AppBranding.logoAsset]).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: AppConstants.appName,
      child: Image.asset(
        AppBranding.logoAsset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        // The label above already names the image for screen readers.
        excludeFromSemantics: true,
      ),
    );
  }
}
