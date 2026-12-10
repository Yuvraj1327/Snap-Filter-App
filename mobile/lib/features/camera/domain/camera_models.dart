import 'dart:typed_data';

enum CameraFacing {
  front,
  back;

  CameraFacing get opposite =>
      this == CameraFacing.front ? CameraFacing.back : CameraFacing.front;
}

/// Flash behaviour for photo capture.
enum CameraFlash {
  off,
  auto,
  on;

  CameraFlash get next => switch (this) {
        CameraFlash.off => CameraFlash.auto,
        CameraFlash.auto => CameraFlash.on,
        CameraFlash.on => CameraFlash.off,
      };
}

enum CameraFailureKind {
  /// The user refused (or has not granted) camera access.
  permissionDenied,

  /// Camera access is blocked by device policy (iOS restrictions / parental controls).
  permissionRestricted,

  /// The device reports no usable camera.
  noCamera,

  /// Camera hardware/driver error, camera in use by another app, etc.
  unavailable,
}

/// Failure opening or using the camera. Always carries a user-presentable message.
class CameraFailure implements Exception {
  const CameraFailure(this.kind, this.message);

  final CameraFailureKind kind;
  final String message;

  @override
  String toString() => 'CameraFailure($kind): $message';
}

enum FramePixelFormat { nv21, bgra8888 }

/// One preview frame handed to the face tracker. [rotationDegrees] is the
/// clockwise rotation needed to make the image upright for detection.
class CameraFrame {
  const CameraFrame({
    required this.bytes,
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.format,
    required this.rotationDegrees,
    required this.mirrored,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final int bytesPerRow;
  final FramePixelFormat format;
  final int rotationDegrees;

  /// True for the front camera: the preview is shown mirrored.
  final bool mirrored;

  /// Size of the image after applying [rotationDegrees]; detection results are
  /// expressed in this coordinate space.
  ({int width, int height}) get uprightSize =>
      (rotationDegrees == 90 || rotationDegrees == 270)
          ? (width: height, height: width)
          : (width: width, height: height);
}

/// What the camera ended up using after [CameraService.open].
class CameraSetup {
  const CameraSetup({
    required this.facing,
    required this.previewAspectRatio,
    required this.canSwitch,
    required this.supportsFlash,
  });

  final CameraFacing facing;

  /// Portrait width / height of the preview (e.g. 0.75 for 4:3).
  final double previewAspectRatio;

  /// More than one camera is available.
  final bool canSwitch;
  final bool supportsFlash;
}
