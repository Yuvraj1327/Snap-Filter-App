import 'dart:io' show Platform;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../utils/app_logger.dart';
import '../domain/camera_models.dart';
import 'camera_service.dart';
import 'image_rotation.dart';

/// [CameraService] backed by the official `camera` plugin (CameraX on Android,
/// AVFoundation on iOS). Permission is requested by the plugin when the camera
/// is first opened; refusals surface as [CameraFailure].
class CameraPluginService implements CameraService {
  CameraPluginService({this.resolution = ResolutionPreset.high});

  /// `high` (720p) balances preview quality and analysis cost. Use `medium`
  /// on low-end devices.
  final ResolutionPreset resolution;

  CameraController? _controller;
  CameraDescription? _description;
  List<CameraDescription>? _cameras;
  bool _streaming = false;

  @override
  Future<CameraSetup> open(CameraFacing facing) async {
    await close();

    final cameras = _cameras ??= await _listCameras();
    if (cameras.isEmpty) {
      throw const CameraFailure(
          CameraFailureKind.noCamera, 'No camera was found on this device.');
    }

    final wanted =
        facing == CameraFacing.front ? CameraLensDirection.front : CameraLensDirection.back;
    final description = cameras.firstWhere(
      (c) => c.lensDirection == wanted,
      orElse: () => cameras.first,
    );

    final controller = CameraController(
      description,
      resolution,
      enableAudio: false, // photos only: no microphone permission needed
      imageFormatGroup:
          Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );
    try {
      await controller.initialize();
    } on CameraException catch (e) {
      await controller.dispose();
      throw _failureFor(e);
    } on Object catch (e) {
      await controller.dispose();
      AppLogger.error('Camera initialisation failed', e);
      throw const CameraFailure(
          CameraFailureKind.unavailable, 'The camera could not be started.');
    }

    _controller = controller;
    _description = description;

    final actual = description.lensDirection == CameraLensDirection.front
        ? CameraFacing.front
        : CameraFacing.back;
    final size = controller.value.previewSize;
    // previewSize is landscape (w > h); the portrait aspect ratio is h / w.
    final aspect = (size == null || size.width == 0) ? 0.75 : size.height / size.width;

    var flashOk = actual == CameraFacing.back;
    if (flashOk) {
      try {
        await controller.setFlashMode(FlashMode.off);
      } on Object {
        flashOk = false;
      }
    }

    return CameraSetup(
      facing: actual,
      previewAspectRatio: aspect,
      canSwitch: cameras.map((c) => c.lensDirection).toSet().length > 1,
      supportsFlash: flashOk,
    );
  }

  Future<List<CameraDescription>> _listCameras() async {
    try {
      return await availableCameras();
    } on CameraException catch (e) {
      throw _failureFor(e);
    }
  }

  CameraFailure _failureFor(CameraException e) {
    switch (e.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
        return const CameraFailure(CameraFailureKind.permissionDenied,
            'Camera access was denied. Allow it to use filters.');
      case 'CameraAccessRestricted':
        return const CameraFailure(CameraFailureKind.permissionRestricted,
            'Camera access is restricted on this device.');
      default:
        AppLogger.error('Camera error ${e.code}', e.description);
        return const CameraFailure(CameraFailureKind.unavailable,
            'The camera could not be started. It may be in use by another app.');
    }
  }

  @override
  Widget buildPreview() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    return CameraPreview(c);
  }

  @override
  Future<void> setFlash(CameraFlash flash) async {
    final c = _requireController();
    await c.setFlashMode(switch (flash) {
      CameraFlash.off => FlashMode.off,
      CameraFlash.auto => FlashMode.auto,
      CameraFlash.on => FlashMode.always,
    });
  }

  @override
  Future<String> capture() async {
    final c = _requireController();
    try {
      final file = await c.takePicture();
      return file.path;
    } on CameraException catch (e) {
      AppLogger.error('Capture failed ${e.code}', e.description);
      throw const CameraFailure(
          CameraFailureKind.unavailable, 'The photo could not be taken. Try again.');
    }
  }

  @override
  Future<void> startFrames(FrameCallback onFrame) async {
    final c = _requireController();
    final description = _description!;
    if (_streaming) return;
    _streaming = true;
    await c.startImageStream((image) {
      if (image.planes.length != 1) return; // NV21 / BGRA arrive as one plane
      final plane = image.planes.first;
      final isAndroid = Platform.isAndroid;
      onFrame(CameraFrame(
        bytes: plane.bytes,
        width: image.width,
        height: image.height,
        bytesPerRow: plane.bytesPerRow,
        format: isAndroid ? FramePixelFormat.nv21 : FramePixelFormat.bgra8888,
        rotationDegrees: frameRotationDegrees(
          sensorOrientation: description.sensorOrientation,
          deviceOrientationDegrees: _deviceOrientationDegrees(c.value.deviceOrientation),
          isFrontCamera: description.lensDirection == CameraLensDirection.front,
          isAndroid: isAndroid,
        ),
        mirrored: description.lensDirection == CameraLensDirection.front,
      ));
    });
  }

  @override
  Future<void> stopFrames() async {
    final c = _controller;
    if (!_streaming) return;
    _streaming = false;
    if (c != null && c.value.isInitialized && c.value.isStreamingImages) {
      try {
        await c.stopImageStream();
      } on Object catch (e) {
        AppLogger.error('stopImageStream failed', e);
      }
    }
  }

  @override
  Future<void> close() async {
    final c = _controller;
    _controller = null;
    _description = null;
    if (c == null) return;
    try {
      if (_streaming && c.value.isInitialized && c.value.isStreamingImages) {
        await c.stopImageStream();
      }
    } on Object catch (e) {
      AppLogger.error('stopImageStream on close failed', e);
    }
    _streaming = false;
    try {
      await c.dispose();
    } on Object catch (e) {
      AppLogger.error('Camera dispose failed', e);
    }
  }

  CameraController _requireController() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      throw const CameraFailure(
          CameraFailureKind.unavailable, 'The camera is not ready.');
    }
    return c;
  }

  static int _deviceOrientationDegrees(DeviceOrientation o) => switch (o) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 90,
        DeviceOrientation.portraitDown => 180,
        DeviceOrientation.landscapeRight => 270,
      };

  @visibleForTesting
  static int deviceOrientationDegrees(DeviceOrientation o) => _deviceOrientationDegrees(o);
}
