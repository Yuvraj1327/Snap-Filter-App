import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../domain/camera_models.dart';
import 'camera_kit_bridge.dart';
import 'camera_service.dart';

/// [CameraService] for Snap Camera Kit. Camera Kit owns the camera: it opens it, renders the Lens onto
/// the live image and draws the result into the preview this service embeds. The Flutter `camera`
/// plugin and ML Kit stay closed while this is in use (never two camera sessions at once).
///
/// Frames are never handed to Dart, so [startFrames] does nothing; there is no flash control and
/// capture returns an image that already has the Lens in it.
class CameraKitCameraService implements CameraService {
  CameraKitCameraService(this._bridge);

  final CameraKitBridge _bridge;

  @override
  Future<CameraSetup> open(CameraFacing facing) => _bridge.prepare(facing);

  @override
  Widget buildPreview() {
    if (!(kIsWeb ? false : Platform.isAndroid)) return const SizedBox.shrink();
    // Hybrid composition: Camera Kit renders into a SurfaceView, which needs it.
    return PlatformViewLink(
      viewType: cameraKitViewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) => PlatformViewsService.initExpensiveAndroidView(
        id: params.id,
        viewType: cameraKitViewType,
        layoutDirection: TextDirection.ltr,
        creationParamsCodec: const StandardMessageCodec(),
        onFocus: () => params.onFocusChanged(true),
      )
        ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
        ..create(),
    );
  }

  @override
  Future<void> setFlash(CameraFlash flash) async {
    // Not supported: the controller hides the flash button (CameraSetup.supportsFlash is false).
    throw const CameraFailure(CameraFailureKind.unavailable, 'Flash is not available with Snap Lenses.');
  }

  @override
  Future<String> capture() => _bridge.capture();

  @override
  Future<void> startFrames(FrameCallback onFrame) async {}

  @override
  Future<void> stopFrames() async {}

  @override
  Future<void> close() => _bridge.release();
}
