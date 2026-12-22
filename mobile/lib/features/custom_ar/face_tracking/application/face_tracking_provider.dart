// Providers of the face-tracking feature. They live next to the controller (`face_tracking_controller.dart`) so the
// controller can read the repository; this file is the single import for screens that only want the providers.
export 'face_tracking_controller.dart' show faceTrackingControllerProvider, faceTrackingRepositoryProvider;
