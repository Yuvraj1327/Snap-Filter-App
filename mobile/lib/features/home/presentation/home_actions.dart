import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/app_routes.dart';
import '../../ads/application/ad_controller.dart';

/// Opens the AR camera. Back from it is a good moment for a (rarely shown) full-screen ad, never
/// while the camera is open or a photo is being taken.
Future<void> openCamera(BuildContext context, WidgetRef ref) async {
  await context.push(AppRoutes.camera);
  if (context.mounted) await ref.read(adControllerProvider.notifier).maybeShowInterstitial();
}

/// Opens the Explore / "See all" list, optionally on one category.
void openExplore(BuildContext context, {String? categoryId}) {
  final uri = Uri(path: AppRoutes.explore, queryParameters: {'category': ?categoryId});
  context.push(uri.toString());
}
