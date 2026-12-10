import '../domain/face_models.dart';

/// Turns noisy per-frame detections into a stable tracking status: brief
/// dropouts (blinks, motion blur) do not flicker the UI, genuine loss is
/// reported after [lossGrace], and recovery is immediate.
class FaceTrackingStabilizer {
  FaceTrackingStabilizer({this.lossGrace = const Duration(milliseconds: 600)});

  final Duration lossGrace;

  DateTime? _lastSeen;
  bool _everSeen = false;
  FaceTrackingStatus _status = FaceTrackingStatus.searching;

  FaceTrackingStatus get status => _status;

  /// Call once per processed frame. [faceCount] may be 0.
  FaceTrackingStatus update(int faceCount, DateTime now) {
    if (faceCount > 0) {
      _lastSeen = now;
      _everSeen = true;
      _status = FaceTrackingStatus.tracking;
    } else if (_lastSeen == null) {
      _status = FaceTrackingStatus.searching;
    } else if (now.difference(_lastSeen!) >= lossGrace) {
      _status = _everSeen ? FaceTrackingStatus.lost : FaceTrackingStatus.searching;
    }
    // Within the grace period the previous status is kept.
    return _status;
  }

  void reset() {
    _lastSeen = null;
    _everSeen = false;
    _status = FaceTrackingStatus.searching;
  }
}
