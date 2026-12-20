import 'dart:ui';

/// Facial feature points exposed by the tracker (names follow ML Kit's set,
/// which is what the current engine provides; a different engine may offer more).
enum FacePoint {
  leftEye,
  rightEye,
  noseBase,
  leftMouth,
  rightMouth,
  bottomMouth,
  leftCheek,
  rightCheek,
  leftEar,
  rightEar,
}

/// A face as reported by a tracker, in the coordinate space of the upright
/// camera image (see [FaceFrame.imageSize]).
class TrackedFace {
  const TrackedFace({
    required this.boundingBox,
    this.trackingId,
    this.points = const {},
    this.contours = const [],
    this.faceOval = const [],
    this.headYaw,
    this.headPitch,
    this.headRoll,
    this.smilingProbability,
  });

  final Rect boundingBox;

  /// Stable across frames while the face stays tracked; null if unsupported.
  final int? trackingId;
  final Map<FacePoint, Offset> points;

  /// Face outline / feature contours as polylines.
  final List<List<Offset>> contours;

  /// The face outline (forehead, cheeks, jaw, chin) as a closed polyline; empty when the tracker gives
  /// none. Used to fit beards to the jaw.
  final List<Offset> faceOval;

  /// Head rotation in degrees: yaw (left/right), pitch (up/down), roll (tilt).
  final double? headYaw;
  final double? headPitch;
  final double? headRoll;
  final double? smilingProbability;
}

/// Faces found in one camera frame.
class FaceFrame {
  const FaceFrame({
    required this.faces,
    required this.imageSize,
    required this.mirrored,
  });

  static const empty = FaceFrame(faces: [], imageSize: Size.zero, mirrored: false);

  final List<TrackedFace> faces;

  /// Upright image size that the face coordinates refer to.
  final Size imageSize;

  /// Front-camera previews are mirrored; overlays must mirror too.
  final bool mirrored;
}

enum FaceTrackingStatus {
  /// Tracking is not running.
  idle,

  /// Running, no face seen recently.
  searching,

  /// At least one face is being tracked.
  tracking,

  /// A face was tracked a moment ago and has just been lost (grace period over).
  lost,
}
