import 'package:flutter/widgets.dart';

import '../domain/ar_models.dart';
import '../domain/face_models.dart';

/// Boundary between the app and whichever AR SDK is chosen. The camera screen
/// talks only to this interface, so swapping the SDK touches one implementation.
///
/// Responsibilities kept behind it: filter loading/rendering, face-aligned
/// drawing and the engine's own lifecycle. Camera access and permissions stay
/// outside (see `CameraService`).
abstract interface class ArEngine {
  ArCapabilities get capabilities;

  /// Prepares the engine (load models, create GL contexts...). Idempotent.
  Future<void> initialize();

  /// Applies [filter], or removes the active one when null. [assetPath] is the
  /// local, already-downloaded asset file (format defined by the SDK).
  /// Switching filters must not restart the camera. Throws
  /// [ArEngineUnavailable] if the engine cannot render filters.
  Future<void> applyFilter(ArFilter? filter, {String? assetPath});

  /// Returns a still photo with the active filter rendered into it: an upright
  /// image that matches what the user saw in the preview. [photoPath] is the
  /// raw camera still. Throws [ArEngineUnavailable] if unsupported. Callers must
  /// never save the raw photo in place of this when a filter is active.
  Future<String> composeCapture(String photoPath);

  /// Feeds the latest tracking result to the renderer.
  void onFaces(FaceFrame frame);

  /// Overlay drawn above the camera preview (filters). Empty when nothing is active.
  Widget buildOverlay(BuildContext context);

  /// Releases rendering resources.
  Future<void> dispose();
}

/// An engine that opens and drives the camera itself (Snap Camera Kit). With one of these active the
/// controller must not open the Flutter camera plugin or run ML Kit analysis (never two camera
/// sessions), and a captured photo already has the filter in it: there is nothing to compose.
abstract interface class CameraOwningArEngine implements ArEngine {}
