import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../routing/app_routes.dart';
import '../../ads/application/ad_controller.dart';
import '../../filters/domain/explore_filter.dart';

/// Opens the AR camera; with [tryOn] it starts in the engine that filter needs and applies it. Back from it is a good moment for a (rarely shown) full-screen ad, never
/// while the camera is open or a photo is being taken.
Future<void> openCamera(BuildContext context, WidgetRef ref, {TryOnRequest? tryOn}) async {
  await context.push(AppRoutes.camera, extra: tryOn);
  if (context.mounted) await ref.read(adControllerProvider.notifier).maybeShowInterstitial();
}

/// Opens the Explore / "See all" list, optionally on one category.
void openExplore(BuildContext context, {String? categoryId}) {
  final uri = Uri(path: AppRoutes.explore, queryParameters: {'category': ?categoryId});
  context.push(uri.toString());
}
