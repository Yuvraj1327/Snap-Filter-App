import '../domain/camera_models.dart';
import '../domain/face_models.dart';

/// Detects and tracks faces in camera frames.
abstract interface class FaceTracker {
  Future<FaceFrame> process(CameraFrame frame);

  /// Releases native resources.
  Future<void> close();
}
