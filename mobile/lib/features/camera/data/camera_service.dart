import 'package:flutter/widgets.dart';

import '../domain/camera_models.dart';

typedef FrameCallback = void Function(CameraFrame frame);

/// Camera hardware access (platform integration). One instance owns at most
/// one open camera. Failures are reported as [CameraFailure].
abstract interface class CameraService {
  /// Opens the camera for [facing] (falling back to whatever exists), starting
  /// the preview and releasing any previously opened camera.
  Future<CameraSetup> open(CameraFacing facing);

  /// Live preview widget for the open camera.
  Widget buildPreview();

  Future<void> setFlash(CameraFlash flash);

  /// Takes a still photo and returns the file path.
  Future<String> capture();

  /// Starts delivering preview frames for analysis.
  Future<void> startFrames(FrameCallback onFrame);

  Future<void> stopFrames();

  /// Releases the camera and all native resources. Safe to call repeatedly.
  Future<void> close();
}
