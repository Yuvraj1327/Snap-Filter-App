import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/connectivity/connectivity_controller.dart';
import '../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../custom_ar/prototype/data/custom_ar_engine.dart';
import '../../custom_ar/prototype/data/custom_ar_model_store.dart';
import '../../custom_ar/renderer/application/ar_renderer_controller.dart' show arRendererRepositoryProvider;

/// The 3D engine of the gallery photo try-on: its own instance (the camera's engine belongs to the camera screen), over the same
/// renderer, model library and model store. A downloaded model is never opened without a verified connection.
final photoTryOnEngineProvider = Provider.autoDispose<CustomArEngine>((ref) {
  final engine = CustomArEngine(
    renderer: ref.watch(arRendererRepositoryProvider),
    loadLibrary: () => ref.read(customArLibraryProvider.future),
    resolveModel: (spec) {
      if (ref.read(connectivityControllerProvider).isOffline) throw const CustomArModelException('offline');
      return ref.read(customArModelStoreProvider).ensure(spec);
    },
  );
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});
