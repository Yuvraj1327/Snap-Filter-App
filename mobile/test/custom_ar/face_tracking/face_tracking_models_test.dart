import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/camera/ar/face_coordinate_mapper.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_config.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';

import 'tracking_fixtures.dart';

void main() {
  group('FaceTrackingFrame parsing', () {
    test('parses a tracked frame with separate raw and smoothed channels', () {
      final f = FaceTrackingFrame.fromMap(frameEvent());
      expect(f.status, TrackingStatus.tracking);
      expect(f.faceFound, isTrue);
      expect(f.faceVisible, isTrue);
      expect(f.timestampMs, 1000);
      expect((f.width, f.height, f.rotationDegrees), (480, 640, 270));
      expect(f.mirrored, isTrue);
      expect(f.facingFront, isTrue);
      expect(f.confidence, isNull); // MediaPipe gives none: never invented
      expect(f.raw!.landmarkCount, 478);
      expect(f.smoothed!.landmarkCount, 478);
      expect(identical(f.raw, f.smoothed), isFalse);
      expect(f.raw!.blendshapes!['jawOpen'], 0.2);
      expect(f.raw!.matrix, hasLength(16));
      expect(f.raw!.pose!.yaw, 0);
      expect(f.stats.trackerFps, 29);
      expect(f.stats.inferenceMs, 12.5);
      expect(f.stats.droppedFrames, 2);
      expect(f.delegate, 'cpu');
    });

    test('accepts a plain List of numbers for landmarks as well as a Float32List', () {
      final e = frameEvent(raw: {
        'landmarks': List<double>.filled(478 * 3, 0.25),
        'matrix': null,
        'blendshapes': null,
        'pose': null,
      }, smoothed: null);
      final f = FaceTrackingFrame.fromMap(e);
      expect(f.raw!.landmark(10), const FaceLandmark(0.25, 0.25, 0.25));
    });

    for (final status in ['searching', 'lost']) {
      test('a "$status" frame carries no data and is not visible', () {
        final f = FaceTrackingFrame.fromMap(frameEvent(status: status, faceFound: false));
        expect(f.status.name, status);
        expect(f.faceFound, isFalse);
        expect(f.faceVisible, isFalse);
        expect(f.raw, isNull);
        expect(f.smoothed, isNull);
      });
    }

    test('a held frame (inside the grace period) is visible and keeps only smoothed data', () {
      final f = FaceTrackingFrame.fromMap(frameEvent(status: 'held', faceFound: false, raw: null));
      expect(f.faceFound, isFalse);
      expect(f.faceVisible, isTrue);
      expect(f.raw, isNull);
      expect(f.smoothed!.landmarkCount, 478);
    });

    test('rotation must be 0, 90, 180 or 270', () {
      for (final r in [0, 90, 180, 270]) {
        expect(FaceTrackingFrame.fromMap(frameEvent(rotation: r)).rotationDegrees, r);
      }
      for (final r in [45, -90, 360, 100]) {
        expect(() => FaceTrackingFrame.fromMap(frameEvent(rotation: r)), throwsA(isA<FaceTrackingFormatException>()), reason: '$r');
      }
    });

    test('invalid frames are rejected, never repaired', () {
      final bad = <String, Map<String, Object?>>{
        'wrong schema': {...frameEvent(), 'schema': 2},
        'not a frame': {...frameEvent(), 'type': 'ready'},
        'zero width': frameEvent(width: 0),
        'unknown status': frameEvent(status: 'dancing'),
        'non-finite landmark': frameEvent(raw: channelMap(landmarks: Float32List.fromList([...List.filled(1433, 0.5), double.nan]))),
        'landmarks not multiple of 3': frameEvent(raw: channelMap(landmarks: Float32List(10))),
        'matrix of 15': frameEvent(raw: channelMap(landmarks: landmarkData(), matrix: List.filled(15, 0))),
        'non-finite matrix': frameEvent(raw: channelMap(landmarks: landmarkData(), matrix: List.filled(16, double.infinity))),
        'pose with NaN': frameEvent(raw: channelMap(landmarks: landmarkData(), pose: {...poseMap(), 'yaw': double.nan})),
        'found but no landmarks': frameEvent(raw: null),
        'found but status lost': frameEvent(status: 'lost'),
        'mirrored not bool': {...frameEvent(), 'mirrored': 1},
        'bad blendshape': frameEvent(raw: channelMap(landmarks: landmarkData(), blend: {'jawOpen': double.nan})),
      };
      bad.forEach((name, e) {
        expect(() => FaceTrackingFrame.fromMap(e), throwsA(isA<FaceTrackingFormatException>()), reason: name);
        expect(FaceTrackingFrame.tryParse(e), isNull, reason: name);
      });
      expect(FaceTrackingFrame.tryParse('garbage'), isNull);
      expect(FaceTrackingFrame.tryParse(null), isNull);
    });
  });

  group('landmark coordinate normalisation', () {
    test('landmarks are fractions of the upright image and convert to pixels', () {
      final f = FaceTrackingFrame.fromMap(frameEvent(raw: channelMap(landmarks: landmarkData(x: 0.25, y: 0.75, z: -0.1))));
      final lm = f.raw!.landmark(0)!;
      expect(lm.x, closeTo(0.25, 1e-6));
      expect(lm.toPixels(f.imageSize), const Offset(120, 480)); // 480 x 640 upright image
      expect(f.raw!.landmark(477), isNotNull);
      expect(f.raw!.landmark(478), isNull);
      expect(f.raw!.landmark(-1), isNull);
    });

    test('the cover-fit mapper puts the image centre at the view centre, mirrored or not', () {
      for (final mirrored in [false, true]) {
        final m = FaceCoordinateMapper(imageSize: const Size(480, 640), viewSize: const Size(400, 800), mirrored: mirrored);
        final c = m.mapPoint(const Offset(240, 320));
        expect(c.dx, closeTo(200, 1e-6));
        expect(c.dy, closeTo(400, 1e-6));
      }
    });

    test('front-camera mirroring flips x only', () {
      const image = Size(480, 640);
      const view = Size(480, 640);
      final plain = FaceCoordinateMapper(imageSize: image, viewSize: view, mirrored: false).mapPoint(const Offset(120, 200));
      final mirror = FaceCoordinateMapper(imageSize: image, viewSize: view, mirrored: true).mapPoint(const Offset(120, 200));
      expect(plain, const Offset(120, 200));
      expect(mirror.dx, closeTo(480 - 120, 1e-6));
      expect(mirror.dy, plain.dy);
    });
  });

  group('head pose', () {
    test('mirroring for display swaps yaw and roll signs only, and is an involution', () {
      const p = FacePose(yaw: 20, pitch: -10, roll: 5, scale: 1.1, tx: 2, ty: 3, tz: -40);
      final m = p.mirroredForDisplay();
      expect((m.yaw, m.pitch, m.roll), (-20, -10, -5));
      expect((m.scale, m.ty, m.tz), (1.1, 3, -40));
      expect(m.tx, -2);
      final back = m.mirroredForDisplay();
      expect((back.yaw, back.pitch, back.roll, back.tx), (20, -10, 5, 2));
    });

    test('fromMap needs every finite number', () {
      expect(FacePose.fromMap(poseMap(yaw: 12, pitch: -3, roll: 4)).yaw, 12);
      expect(() => FacePose.fromMap({'yaw': 1}), throwsA(isA<FaceTrackingFormatException>()));
      expect(() => FacePose.fromMap({...poseMap(), 'roll': double.infinity}), throwsA(isA<FaceTrackingFormatException>()));
    });

    test('the matrix reaches Dart column-major with the translation in the last column', () {
      final f = FaceTrackingFrame.fromMap(frameEvent(raw: channelMap(landmarks: landmarkData(), matrix: yawMatrix(30, scale: 1.2, tx: 4, ty: -2, tz: -60))));
      final m = f.raw!.matrix!;
      expect((m[12], m[13], m[14], m[15]), (4, -2, -60, 1));
      expect(m[0], closeTo(1.2 * 0.8660254, 1e-5)); // scale * cos(30 deg)
    });
  });

  group('config', () {
    test('serialises every setting the native side reads', () {
      final map = const FaceTrackingConfig().copyWith(delegate: TrackingDelegate.gpu, graceMs: 400, smoothingEnabled: false).toMap();
      expect(map['delegate'], 'gpu');
      expect(map['graceMs'], 400);
      expect(map['smoothingEnabled'], false);
      for (final k in ['landmarks', 'translation', 'rotation', 'scale', 'blendshapes']) {
        expect((map[k]! as Map).keys, containsAll(['minCutoff', 'beta']));
      }
      expect(const FaceTrackingConfig().delegate, TrackingDelegate.cpu); // CPU until device-benchmarked
    });
  });
}
