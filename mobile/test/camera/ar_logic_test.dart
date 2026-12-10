import 'dart:math' show Point;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:snap_filter_app/features/camera/ar/adaptive_throttle.dart';
import 'package:snap_filter_app/features/camera/ar/face_coordinate_mapper.dart';
import 'package:snap_filter_app/features/camera/ar/face_tracking_stabilizer.dart';
import 'package:snap_filter_app/features/camera/data/camera_plugin_service.dart';
import 'package:snap_filter_app/features/camera/data/image_rotation.dart';
import 'package:snap_filter_app/features/camera/data/mlkit_face_tracker.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';

void main() {
  group('FaceCoordinateMapper (cover fit)', () {
    test('same aspect ratio: pure scaling, no offset', () {
      final m = FaceCoordinateMapper(
          imageSize: const Size(480, 640), viewSize: const Size(960, 1280), mirrored: false);
      expect(m.scale, 2.0);
      expect(m.mapPoint(const Offset(100, 200)), const Offset(200, 400));
      expect(m.mapRect(const Rect.fromLTWH(10, 20, 30, 40)), const Rect.fromLTWH(20, 40, 60, 80));
    });

    test('taller view than image: scales to fill height, crops the sides', () {
      // image 400x400 in a 400x800 view -> scale 2, x offset -200.
      final m = FaceCoordinateMapper(
          imageSize: const Size(400, 400), viewSize: const Size(400, 800), mirrored: false);
      expect(m.scale, 2.0);
      expect(m.mapPoint(const Offset(200, 200)), const Offset(200, 400)); // centre stays centred
      expect(m.mapPoint(const Offset(0, 0)), const Offset(-200, 0));
    });

    test('wider view than image: scales to fill width, crops top and bottom', () {
      final m = FaceCoordinateMapper(
          imageSize: const Size(400, 800), viewSize: const Size(800, 800), mirrored: false);
      expect(m.scale, 2.0);
      expect(m.mapPoint(const Offset(200, 400)), const Offset(400, 400));
      expect(m.mapPoint(const Offset(0, 0)), const Offset(0, -400));
    });

    test('front camera mirrors horizontally', () {
      final m = FaceCoordinateMapper(
          imageSize: const Size(480, 640), viewSize: const Size(480, 640), mirrored: true);
      expect(m.mapPoint(const Offset(100, 50)), const Offset(380, 50));
      // A rect keeps positive width after mirroring.
      final r = m.mapRect(const Rect.fromLTWH(100, 50, 40, 60));
      expect(r.left, 340);
      expect(r.width, 40);
    });
  });

  group('FaceTrackingStabilizer', () {
    final t0 = DateTime(2026, 12, 9, 12);
    DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

    test('searching until the first face, then tracking', () {
      final s = FaceTrackingStabilizer();
      expect(s.update(0, at(0)), FaceTrackingStatus.searching);
      expect(s.update(0, at(1000)), FaceTrackingStatus.searching);
      expect(s.update(1, at(1100)), FaceTrackingStatus.tracking);
    });

    test('short dropouts do not flicker to lost', () {
      final s = FaceTrackingStabilizer(lossGrace: const Duration(milliseconds: 600));
      s.update(1, at(0));
      expect(s.update(0, at(200)), FaceTrackingStatus.tracking);
      expect(s.update(0, at(500)), FaceTrackingStatus.tracking);
    });

    test('loss is reported after the grace period, recovery is immediate', () {
      final s = FaceTrackingStabilizer(lossGrace: const Duration(milliseconds: 600));
      s.update(1, at(0));
      expect(s.update(0, at(650)), FaceTrackingStatus.lost);
      expect(s.update(0, at(2000)), FaceTrackingStatus.lost);
      expect(s.update(2, at(2100)), FaceTrackingStatus.tracking);
    });

    test('reset returns to searching', () {
      final s = FaceTrackingStabilizer()..update(1, at(0));
      s.reset();
      expect(s.status, FaceTrackingStatus.searching);
      expect(s.update(0, at(5000)), FaceTrackingStatus.searching);
    });
  });

  group('AdaptiveThrottle', () {
    final t0 = DateTime(2026, 12, 9, 12);

    test('enforces the minimum gap between frames', () {
      final th = AdaptiveThrottle();
      expect(th.shouldProcess(t0), isTrue);
      th.started(t0);
      expect(th.shouldProcess(t0.add(const Duration(milliseconds: 30))), isFalse);
      expect(th.shouldProcess(t0.add(const Duration(milliseconds: 70))), isTrue);
    });

    test('backs off when processing is slow and recovers when it speeds up', () {
      final th = AdaptiveThrottle();
      for (var i = 0; i < 30; i++) {
        th.finished(const Duration(milliseconds: 300));
      }
      expect(th.interval, th.maxInterval);
      for (var i = 0; i < 60; i++) {
        th.finished(const Duration(milliseconds: 5));
      }
      expect(th.interval, th.minInterval);
    });
  });

  group('frameRotationDegrees', () {
    int rot(int sensor, int device, {required bool front, required bool android}) =>
        frameRotationDegrees(
          sensorOrientation: sensor,
          deviceOrientationDegrees: device,
          isFrontCamera: front,
          isAndroid: android,
        );

    test('iOS uses the sensor orientation only', () {
      expect(rot(90, 0, front: false, android: false), 90);
      expect(rot(270, 90, front: true, android: false), 270);
    });

    test('Android back camera in portrait', () => expect(rot(90, 0, front: false, android: true), 90));
    test('Android front camera in portrait', () => expect(rot(270, 0, front: true, android: true), 270));
    test('Android compensates device rotation (back vs front differ)', () {
      expect(rot(90, 90, front: false, android: true), 0);
      expect(rot(270, 90, front: true, android: true), 0);
      expect(rot(90, 270, front: false, android: true), 180);
    });

    test('device orientation to degrees', () {
      expect(CameraPluginService.deviceOrientationDegrees(DeviceOrientation.portraitUp), 0);
      expect(CameraPluginService.deviceOrientationDegrees(DeviceOrientation.landscapeLeft), 90);
      expect(CameraPluginService.deviceOrientationDegrees(DeviceOrientation.portraitDown), 180);
      expect(CameraPluginService.deviceOrientationDegrees(DeviceOrientation.landscapeRight), 270);
    });
  });

  group('CameraFrame.uprightSize', () {
    CameraFrame frame(int rot) => CameraFrame(
          bytes: Uint8List(0),
          width: 640,
          height: 480,
          bytesPerRow: 640,
          format: FramePixelFormat.nv21,
          rotationDegrees: rot,
          mirrored: false,
        );
    test('swaps width and height for 90/270', () {
      expect(frame(90).uprightSize, (width: 480, height: 640));
      expect(frame(270).uprightSize, (width: 480, height: 640));
      expect(frame(0).uprightSize, (width: 640, height: 480));
      expect(frame(180).uprightSize, (width: 640, height: 480));
    });
  });

  group('ML Kit face conversion', () {
    test('maps box, tracking id, pose, landmarks and contours', () {
      final face = Face(
        boundingBox: const Rect.fromLTWH(10, 20, 100, 120),
        landmarks: {
          for (final t in FaceLandmarkType.values) t: null,
          FaceLandmarkType.leftEye: FaceLandmark(type: FaceLandmarkType.leftEye, position: const Point(40, 60)),
          FaceLandmarkType.noseBase: FaceLandmark(type: FaceLandmarkType.noseBase, position: const Point(60, 90)),
        },
        contours: {
          for (final t in FaceContourType.values) t: null,
          FaceContourType.face: FaceContour(type: FaceContourType.face, points: const [Point(1, 2), Point(3, 4)]),
        },
        headEulerAngleX: 5,
        headEulerAngleY: -12,
        headEulerAngleZ: 3,
        trackingId: 7,
        smilingProbability: 0.9,
      );
      final tracked = MlKitFaceTracker.trackedFaceFromMlKit(face);
      expect(tracked.boundingBox, const Rect.fromLTWH(10, 20, 100, 120));
      expect(tracked.trackingId, 7);
      expect(tracked.headYaw, -12);
      expect(tracked.headPitch, 5);
      expect(tracked.headRoll, 3);
      expect(tracked.points, {FacePoint.leftEye: const Offset(40, 60), FacePoint.noseBase: const Offset(60, 90)});
      expect(tracked.contours.single, [const Offset(1, 2), const Offset(3, 4)]);
    });
  });

  test('flash cycles off -> auto -> on -> off', () {
    expect(CameraFlash.off.next, CameraFlash.auto);
    expect(CameraFlash.auto.next, CameraFlash.on);
    expect(CameraFlash.on.next, CameraFlash.off);
  });

  test('camera facing opposite', () {
    expect(CameraFacing.front.opposite, CameraFacing.back);
    expect(CameraFacing.back.opposite, CameraFacing.front);
  });
}
