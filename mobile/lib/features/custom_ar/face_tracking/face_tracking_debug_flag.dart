/// The development face-tracking screen exists only in builds made with `--dart-define=FACE_TRACKING_DEBUG=true`.
/// It is never part of the production camera UI.
const bool faceTrackingDebugEnabled = bool.fromEnvironment('FACE_TRACKING_DEBUG');
