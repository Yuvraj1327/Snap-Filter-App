import 'package:flutter/widgets.dart';

import '../../../../utils/app_logger.dart';
import '../../../camera/data/camera_service.dart';
import '../../../camera/domain/camera_models.dart';
import '../../face_tracking/data/face_tracking_repository.dart';
import '../../face_tracking/domain/face_tracking_config.dart';
import '../../face_tracking/presentation/face_tracking_preview.dart';
import '../../renderer/data/ar_renderer_repository.dart';
import '../../renderer/domain/renderer_models.dart';

/// The camera of the custom 3D engine. It is the Phase 2 native session (CameraX or AVFoundation + MediaPipe) exposed through the
/// app's [CameraService] interface, so the camera screen treats it like any other backend. There is exactly one camera session:
/// this one. The Flutter `camera` plugin and Snap Camera Kit stay closed while it runs (the controller closes the other camera
/// before opening this one, and the native `ArSessionRegistry` refuses a second owner).
///
/// Frames never reach Dart: tracking results go straight to the renderer natively, and a photo is composited natively.
class CustomArCameraService implements CameraService {
  CustomArCameraService({
    required FaceTrackingRepository tracking,
    required ArRendererRepository renderer,
    FaceTrackingConfig config = const FaceTrackingConfig(),
  })  : _tracking = tracking,
        _renderer = renderer,
        _config = config;

  final FaceTrackingRepository _tracking;
  final ArRendererRepository _renderer;
  final FaceTrackingConfig _config;

  /// Landmark / blendshape arrays in the tracking events. Off in normal use (tracking goes straight to the renderer natively
  /// and Dart only needs the status); the development overlay switches it on.
  bool _fullDetail = false;
  bool get fullDetail => _fullDetail;

  Future<void> setFullDetail(bool full) async {
    _fullDetail = full;
    try {
      await _tracking.setFullDetail(full);
    } on Object catch (e) {
      AppLogger.error('Could not switch the tracking detail', e);
    }
  }

  /// The repository whose frames the development overlay draws.
  FaceTrackingRepository get tracking => _tracking;

  /// Whether the native tracking-session is available on this device (Android 9+ / iOS with the pods, a camera, the model).
  Future<bool> isAvailable() async {
    final tracking = await _tracking.availability();
    if (!tracking.available) return false;
    return (await _renderer.availability()).available;
  }

  @override
  Future<CameraSetup> open(CameraFacing facing) async {
    try {
      final started = await _tracking.start(front: facing == CameraFacing.front, config: _config.copyWith(fullDetail: _fullDetail));
      return CameraSetup(
        facing: started.facingFront ? CameraFacing.front : CameraFacing.back,
        // The native preview is cover-fitted by the platform view itself; this only matters for plugin-style previews.
        previewAspectRatio: 0.75,
        canSwitch: started.canSwitch,
        supportsFlash: false,
      );
    } on FaceTrackingFailure catch (e) {
      throw CameraFailure(
        switch (e.kind) {
          FaceTrackingFailureKind.permissionDenied => CameraFailureKind.permissionDenied,
          FaceTrackingFailureKind.noCamera => CameraFailureKind.noCamera,
          _ => CameraFailureKind.unavailable,
        },
        'Custom 3D camera could not start (${e.code}).',
      );
    }
  }

  @override
  Widget buildPreview() => const FaceTrackingPreview();

  @override
  Future<void> setFlash(CameraFlash flash) async {
    throw const CameraFailure(CameraFailureKind.unavailable, 'Flash is not available with the 3D camera.');
  }

  /// The preview with the 3D overlay composited on it (what the user sees), as a JPEG in the cache.
  @override
  Future<String> capture() async {
    try {
      final CompositeResult result = await _renderer.captureComposite();
      return result.path;
    } on RendererFailure catch (e) {
      AppLogger.error('3D composite capture failed: ${e.code}');
      throw CameraFailure(CameraFailureKind.unavailable, 'The 3D photo could not be composed (${e.code}).');
    }
  }

  @override
  Future<void> startFrames(FrameCallback onFrame) async {}

  @override
  Future<void> stopFrames() async {}

  @override
  Future<void> close() => _tracking.stop();
}
