import 'package:flutter/widgets.dart';

import '../domain/ar_models.dart';
import '../domain/face_models.dart';
import 'ar_engine.dart';

/// Placeholder used until an AR SDK is approved and integrated. It never
/// pretends to render: [applyFilter] always throws and the overlay is empty.
class UnconfiguredArEngine implements ArEngine {
  const UnconfiguredArEngine();

  static const message =
      'The AR filter engine is not set up yet, so filters cannot be applied.';

  @override
  ArCapabilities get capabilities => const ArCapabilities(
        engineName: 'none (AR SDK not selected)',
        faceLandmarks2d: false,
        faceMesh3d: false,
        customFilters: false,
        rendersFilters: false,
        compositesCapture: false,
        multiFace: false,
        note: 'Awaiting AR SDK decision and licence.',
      );

  @override
  Future<void> initialize() async {}

  @override
  Future<void> applyFilter(ArFilter? filter, {String? assetPath}) async {
    if (filter != null) throw const ArEngineUnavailable(message);
  }

  @override
  Future<String> composeCapture(String photoPath) =>
      throw const ArEngineUnavailable(message);

  @override
  void onFaces(FaceFrame frame) {}

  @override
  Widget buildOverlay(BuildContext context) => const SizedBox.shrink();

  @override
  Future<void> dispose() async {}
}
