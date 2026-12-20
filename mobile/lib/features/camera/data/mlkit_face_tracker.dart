import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../domain/camera_models.dart';
import '../domain/face_models.dart';
import 'face_tracker.dart';

/// Face tracking with Google ML Kit (free, on-device).
///
/// Provides: face boxes, 10 landmarks, contours, head yaw/pitch/roll, a stable
/// tracking id per face and multi-face detection, all in 2D.
/// Does NOT provide: a 3D face mesh, depth, or any rendering. That is why it is
/// only the tracking half of an AR pipeline, not a complete AR face engine.
class MlKitFaceTracker implements FaceTracker {
  MlKitFaceTracker({FaceDetector? detector})
      : _detector = detector ??
            FaceDetector(
              options: FaceDetectorOptions(
                performanceMode: FaceDetectorMode.fast,
                enableLandmarks: true,
                enableContours: true,
                enableTracking: true,
                enableClassification: false,
                minFaceSize: 0.15,
              ),
            );

  final FaceDetector _detector;

  @override
  Future<FaceFrame> process(CameraFrame frame) async {
    final input = InputImage.fromBytes(
      bytes: frame.bytes,
      metadata: InputImageMetadata(
        size: Size(frame.width.toDouble(), frame.height.toDouble()),
        rotation: _rotation(frame.rotationDegrees),
        format: switch (frame.format) {
          FramePixelFormat.nv21 => InputImageFormat.nv21,
          FramePixelFormat.bgra8888 => InputImageFormat.bgra8888,
        },
        bytesPerRow: frame.bytesPerRow,
      ),
    );
    final faces = await _detector.processImage(input);
    final upright = frame.uprightSize;
    return FaceFrame(
      faces: faces.map(trackedFaceFromMlKit).toList(growable: false),
      imageSize: Size(upright.width.toDouble(), upright.height.toDouble()),
      mirrored: frame.mirrored,
    );
  }

  @override
  Future<void> close() => _detector.close();

  static InputImageRotation _rotation(int degrees) => switch (degrees) {
        90 => InputImageRotation.rotation90deg,
        180 => InputImageRotation.rotation180deg,
        270 => InputImageRotation.rotation270deg,
        _ => InputImageRotation.rotation0deg,
      };

  static const _landmarkMap = <FaceLandmarkType, FacePoint>{
    FaceLandmarkType.leftEye: FacePoint.leftEye,
    FaceLandmarkType.rightEye: FacePoint.rightEye,
    FaceLandmarkType.noseBase: FacePoint.noseBase,
    FaceLandmarkType.leftMouth: FacePoint.leftMouth,
    FaceLandmarkType.rightMouth: FacePoint.rightMouth,
    FaceLandmarkType.bottomMouth: FacePoint.bottomMouth,
    FaceLandmarkType.leftCheek: FacePoint.leftCheek,
    FaceLandmarkType.rightCheek: FacePoint.rightCheek,
    FaceLandmarkType.leftEar: FacePoint.leftEar,
    FaceLandmarkType.rightEar: FacePoint.rightEar,
  };

  /// Converts an ML Kit [Face] into the engine-neutral [TrackedFace].
  @visibleForTesting
  static TrackedFace trackedFaceFromMlKit(Face face) {
    final points = <FacePoint, Offset>{};
    face.landmarks.forEach((type, landmark) {
      final mapped = _landmarkMap[type];
      if (mapped != null && landmark != null) {
        points[mapped] =
            Offset(landmark.position.x.toDouble(), landmark.position.y.toDouble());
      }
    });
    final contours = <List<Offset>>[
      for (final contour in face.contours.values)
        if (contour != null && contour.points.isNotEmpty)
          [for (final p in contour.points) Offset(p.x.toDouble(), p.y.toDouble())],
    ];
    final oval = face.contours[FaceContourType.face];
    return TrackedFace(
      boundingBox: face.boundingBox,
      trackingId: face.trackingId,
      points: points,
      contours: contours,
      faceOval: oval == null
          ? const []
          : [for (final p in oval.points) Offset(p.x.toDouble(), p.y.toDouble())],
      headYaw: face.headEulerAngleY,
      headPitch: face.headEulerAngleX,
      headRoll: face.headEulerAngleZ,
      smilingProbability: face.smilingProbability,
    );
  }
}
