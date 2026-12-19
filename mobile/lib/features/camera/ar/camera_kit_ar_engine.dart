import 'package:flutter/widgets.dart';

import '../data/camera_kit_bridge.dart';
import '../domain/ar_models.dart';
import '../domain/face_models.dart';
import 'ar_engine.dart';

/// The Snap Camera Kit engine. A "filter" is a Snap Lens (made in Lens Studio): [ArFilter.id] is the
/// Lens id and [ArFilter.categoryId] its Lens Group id. Tracking and rendering happen natively in
/// Camera Kit, so [onFaces] is not used and there is nothing to draw in Flutter.
class CameraKitArEngine implements CameraOwningArEngine {
  CameraKitArEngine(this._bridge);

  final CameraKitBridge _bridge;

  @override
  ArCapabilities get capabilities => const ArCapabilities(
        engineName: 'Snap Camera Kit',
        faceLandmarks2d: true,
        faceMesh3d: true,
        customFilters: true,
        rendersFilters: true,
        compositesCapture: true,
        multiFace: true,
        note: 'Snap Lenses render natively with their own face tracking.',
      );

  Future<List<SnapLens>>? _lenses;

  /// The Lenses of the configured Lens Groups. Fetched once per camera screen: flipping the camera or
  /// coming back from the background rebuilds the strip, which must not query Snap again each time.
  /// A failed query is not kept, so the next call retries.
  Future<List<SnapLens>> lenses() {
    final cached = _lenses;
    if (cached != null) return cached;
    final fresh = _bridge.listLenses();
    _lenses = fresh;
    fresh.then<void>((_) {}, onError: (Object _) {
      if (identical(_lenses, fresh)) _lenses = null;
    });
    return fresh;
  }

  /// Forget the cached Lens list (the "try again" button).
  void refreshLenses() => _lenses = null;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> applyFilter(ArFilter? filter, {String? assetPath}) async {
    if (filter == null) {
      await _bridge.clearLens();
      return;
    }
    final ok = await _bridge.applyLens(filter.id, filter.categoryId);
    if (!ok) throw StateError('Camera Kit could not apply the Lens');
  }

  /// Capture already contains the Lens (see `CameraKitCameraService.capture`), so there is nothing to compose.
  @override
  Future<String> composeCapture(String photoPath) async => photoPath;

  @override
  void onFaces(FaceFrame frame) {}

  @override
  Widget buildOverlay(BuildContext context) => const SizedBox.shrink();

  @override
  Future<void> dispose() async {}
}
