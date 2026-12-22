import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_transform.dart';

import '../face_tracking/tracking_fixtures.dart';

ArVec3 apply(ArTransform3D t, ArVec3 p) {
  final m = t.toMatrix();
  return ArVec3(
    m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12],
    m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
    m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14],
  );
}

void expectVec(ArVec3 a, ArVec3 b, {double eps = 1e-9}) {
  expect(a.x, closeTo(b.x, eps));
  expect(a.y, closeTo(b.y, eps));
  expect(a.z, closeTo(b.z, eps));
}

void main() {
  group('ArTransform3D', () {
    test('identity has the documented column-major layout', () {
      expect(ArTransform3D.identity.toMatrix(), [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
      expect(ArTransform3D.identity.position, ArVec3.zero);
      expect(ArTransform3D.identity.scale, 1);
    });

    test('translation lands in m[12..14]', () {
      final t = ArTransform3D.fromTrs(position: const ArVec3(0.1, -0.2, -0.5));
      expect(t.toMatrix().sublist(12), [0.1, -0.2, -0.5, 1]);
      expect(t.position, const ArVec3(0.1, -0.2, -0.5));
    });

    test('yaw turns +Z toward +X, pitch nods +Z down, roll turns +X toward +Y', () {
      expectVec(apply(ArTransform3D.fromTrs(yawDeg: 90), const ArVec3(0, 0, 1)), const ArVec3(1, 0, 0));
      expectVec(apply(ArTransform3D.fromTrs(pitchDeg: 90), const ArVec3(0, 0, 1)), const ArVec3(0, -1, 0));
      expectVec(apply(ArTransform3D.fromTrs(rollDeg: 90), const ArVec3(1, 0, 0)), const ArVec3(0, 1, 0));
    });

    test('scale is uniform and reported back; it multiplies the offset of a point, not the translation', () {
      final t = ArTransform3D.fromTrs(position: const ArVec3(1, 2, 3), scale: 2);
      expect(t.scale, closeTo(2, 1e-12));
      expectVec(apply(t, const ArVec3(1, 0, 0)), const ArVec3(3, 2, 3));
    });

    test('rotation order is yaw, then pitch, then roll applied as Ry * Rx * Rz', () {
      final t = ArTransform3D.fromTrs(yawDeg: 30, pitchDeg: 20, rollDeg: 10);
      final ry = ArTransform3D.fromTrs(yawDeg: 30);
      final rx = ArTransform3D.fromTrs(pitchDeg: 20);
      final rz = ArTransform3D.fromTrs(rollDeg: 10);
      final composed = ry.multiply(rx).multiply(rz);
      for (var i = 0; i < 16; i++) {
        expect(t.toMatrix()[i], closeTo(composed.toMatrix()[i], 1e-12));
      }
    });

    test('the quaternion matches the rotation and is a unit quaternion', () {
      for (final yaw in [0.0, 45, 120, -170]) {
        for (final pitch in [0.0, 30, -80]) {
          final q = ArTransform3D.fromTrs(yawDeg: yaw.toDouble(), pitchDeg: pitch.toDouble(), rollDeg: 25, scale: 1.7).rotation;
          expect(math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w), closeTo(1, 1e-9));
        }
      }
      final q = ArTransform3D.fromTrs(yawDeg: 90).rotation; // 90 degrees about +Y
      expect(q.y, closeTo(math.sqrt1_2, 1e-9));
      expect(q.w, closeTo(math.sqrt1_2, 1e-9));
      expect(q.x.abs() + q.z.abs(), lessThan(1e-9));
      expect(ArTransform3D.identity.rotation.w, closeTo(1, 1e-12));
    });

    test('multiply applies the right operand first and the identity is neutral', () {
      final t = ArTransform3D.fromTrs(position: const ArVec3(1, 0, 0)).multiply(ArTransform3D.fromTrs(scale: 2));
      expectVec(apply(t, const ArVec3(1, 0, 0)), const ArVec3(3, 0, 0));
      expect(t.multiply(ArTransform3D.identity), t);
      expect(ArTransform3D.identity.multiply(t), t);
    });

    test('toMatrix returns a copy: mutating it never changes the transform', () {
      final t = ArTransform3D.fromTrs(position: const ArVec3(1, 2, 3));
      t.toMatrix()[12] = 99;
      expect(t.position.x, 1);
    });
  });

  group('tryFromMatrix (the transform data parsing)', () {
    List<double> id() => [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];

    test('accepts a valid matrix', () => expect(ArTransform3D.tryFromMatrix(id()), isNotNull));

    test('rejects null, wrong length, NaN and infinity', () {
      expect(ArTransform3D.tryFromMatrix(null), isNull);
      expect(ArTransform3D.tryFromMatrix(id().sublist(0, 15)), isNull);
      expect(ArTransform3D.tryFromMatrix(id()..[12] = double.nan), isNull);
      expect(ArTransform3D.tryFromMatrix(id()..[5] = double.infinity), isNull);
    });

    test('rejects a perspective row and a bad homogeneous 1', () {
      expect(ArTransform3D.tryFromMatrix(id()..[3] = 0.5), isNull);
      expect(ArTransform3D.tryFromMatrix(id()..[15] = 2), isNull);
    });

    test('rejects collapsed and exploding scale', () {
      expect(ArTransform3D.tryFromMatrix(List<double>.filled(16, 0)..[15] = 1), isNull);
      expect(ArTransform3D.tryFromMatrix(id()..[0] = 1e-6), isNull);
      expect(ArTransform3D.tryFromMatrix(id()..[10] = 1e6), isNull);
    });
  });

  group('HeadPoseInput (MediaPipe to renderer interface)', () {
    FaceTrackingFrame frame({String status = 'tracking', bool found = true, List<double>? matrix, bool mirrored = true, int ts = 4242}) =>
        FaceTrackingFrame.fromMap(frameEvent(
          status: status,
          faceFound: found,
          mirrored: mirrored,
          timestampMs: ts,
          raw: found ? channelMap(landmarks: landmarkData(), matrix: matrix ?? yawMatrix(0, tx: 10, ty: -5, tz: -40), pose: poseMap(yaw: 1)) : null,
          smoothed: status == 'lost' || status == 'searching' ? null : channelMap(landmarks: landmarkData(), matrix: matrix ?? yawMatrix(30, tx: 12, ty: -6, tz: -45), pose: poseMap(yaw: 30)),
        ));

    test('converts centimetres to metres, keeping rotation and scale, and carries the metadata', () {
      final input = HeadPoseInput.fromFrame(frame(matrix: yawMatrix(30, scale: 1.1, tx: 12, ty: -6, tz: -45)))!;
      expect(input.smoothed, isTrue);
      expect(input.timestampMs, 4242);
      expect(input.mirrored, isTrue);
      expect(input.confidence, isNull, reason: 'MediaPipe gives no per-face confidence; it is never invented');
      expect(input.headPosition.x, closeTo(0.12, 1e-6));
      expect(input.headPosition.y, closeTo(-0.06, 1e-6));
      expect(input.headPosition.z, closeTo(-0.45, 1e-6));
      expect(input.headTransform.scale, closeTo(1.1, 1e-6));
      // The cm matrix is kept exactly as tracked.
      expect(input.faceMatrixCm[12], closeTo(12, 1e-4));
      expect(input.faceMatrixCm[14], closeTo(-45, 1e-4));
      // 30 degrees of yaw about +Y.
      final q = input.headRotation;
      expect(q.y, closeTo(math.sin(math.pi / 12), 1e-6));
      expect(q.w, closeTo(math.cos(math.pi / 12), 1e-6));
    });

    test('raw and smoothed channels are separate', () {
      final f = frame();
      final smoothed = HeadPoseInput.fromFrame(f)!;
      final raw = HeadPoseInput.fromFrame(f, smoothed: false)!;
      expect(raw.smoothed, isFalse);
      expect(smoothed.headPosition.x, closeTo(0.12, 1e-6));
      expect(raw.headPosition.x, closeTo(0.10, 1e-6));
    });

    test('a held face still has a pose; a lost or searching one does not', () {
      expect(HeadPoseInput.fromFrame(frame(status: 'held', found: false)), isNotNull);
      expect(HeadPoseInput.fromFrame(frame(status: 'lost', found: false)), isNull);
      expect(HeadPoseInput.fromFrame(frame(status: 'searching', found: false)), isNull);
    });

    test('a frame without a usable matrix produces no input (no fake data)', () {
      final noMatrix = FaceTrackingFrame.fromMap(frameEvent(raw: channelMap(landmarks: landmarkData(), pose: poseMap()), smoothed: channelMap(landmarks: landmarkData(), pose: poseMap())));
      expect(HeadPoseInput.fromFrame(noMatrix), isNull);
      final degenerate = frame(matrix: List<double>.filled(16, 0)..[15] = 1);
      expect(HeadPoseInput.fromFrame(degenerate, smoothed: false), isNull);
    });
  });

  group('ModelAdjust', () {
    test('defaults put the model 0.5 m in front of the camera', () {
      expect(ModelAdjust.defaults.toTransform().position, const ArVec3(0, 0, -0.5));
    });

    test('maps every field into the transform', () {
      const a = ModelAdjust(x: 0.1, y: 0.2, z: -0.7, yaw: 20, pitch: 10, roll: 5, scale: 1.5);
      final t = a.toTransform();
      expect(t.position, const ArVec3(0.1, 0.2, -0.7));
      expect(t.scale, closeTo(1.5, 1e-12));
      expect(a.copyWith(yaw: 40).yaw, 40);
      expect(a.copyWith(yaw: 40).x, 0.1);
      expect(a == a.copyWith(), isTrue);
      expect(a == a.copyWith(scale: 2), isFalse);
    });

    test('the matrix survives Float64List round trips', () {
      final m = const ModelAdjust(yaw: 33).toTransform().toMatrix();
      expect(m, isA<Float64List>());
      expect(ArTransform3D.tryFromMatrix(m), isNotNull);
    });
  });
}
