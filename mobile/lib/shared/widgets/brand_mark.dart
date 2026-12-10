import 'package:flutter/material.dart';

import '../../constants/app_constants.dart';
import '../../theme/app_branding.dart';

/// App mark. Shows the configured logo asset, or a monogram placeholder until
/// the client supplies branding (no brand assets are invented).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 88});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final asset = AppBranding.logoAsset;
    return Semantics(
      label: AppConstants.appName,
      child: asset != null
          ? Image.asset(asset, width: size, height: size)
          : Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(size * 0.28),
              ),
              child: Text(
                AppConstants.appName.characters.first.toUpperCase(),
                style: TextStyle(
                  color: scheme.onPrimary,
                  fontSize: size * 0.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
    );
  }
}
