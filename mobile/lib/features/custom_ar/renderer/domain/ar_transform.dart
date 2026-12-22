import 'dart:math' as math;
import 'dart:typed_data';

import '../../face_tracking/domain/face_tracking_models.dart';

/// A 3D vector in METRES.
class ArVec3 {
  const ArVec3(this.x, this.y, this.z);

  static const zero = ArVec3(0, 0, 0);

  final double x;
  final double y;
  final double z;

  @override
  bool operator ==(Object other) => other is ArVec3 && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'ArVec3($x, $y, $z)';
}

/// A unit quaternion (x, y, z, w).
class ArQuaternion {
  const ArQuaternion(this.x, this.y, this.z, this.w);

  static const identity = ArQuaternion(0, 0, 0, 1);

  final double x;
  final double y;
  final double z;
  final double w;

  @override
  String toString() => 'ArQuaternion($x, $y, $z, $w)';
}

/// The reusable 3D transform of the custom AR engine: ONE 4x4 matrix, the same layout on Dart, Kotlin and Swift.
///
/// * Column-major: `m[col * 4 + row]`, the translation in `m[12..14]` (OpenGL / Filament layout, the same as MediaPipe's
///   facial transformation matrix, so a pose passes through without a transpose).
/// * Right-handed, +Y up, the camera looks down -Z.
/// * Units are METRES (the GLB models are in metres). MediaPipe's pose is in centimetres: use [HeadPoseInput.fromFrame].
///
/// Immutable; the matrix is copied on the way in and out.
class ArTransform3D {
  ArTransform3D._(this._m);

  static final identity = ArTransform3D._(Float64List.fromList(const [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]));

  final Float64List _m;

  /// A copy of the 16 numbers.
  Float64List toMatrix() => Float64List.fromList(_m);

  /// Wraps a 16-number column-major matrix. Returns null when it is not a usable rigid transform with uniform-ish scale:
  /// wrong length, NaN/Infinity, a perspective bottom row, or a collapsed / exploding scale.
  static ArTransform3D? tryFromMatrix(List<double>? values) {
    if (values == null || values.length != 16) return null;
    for (final v in values) {
      if (!v.isFinite) return null;
    }
    const eps = 1e-3;
    if (values[3].abs() > eps || values[7].abs() > eps || values[11].abs() > eps || (values[15] - 1).abs() > eps) return null;
    for (var c = 0; c < 3; c++) {
      final len = math.sqrt(values[c * 4] * values[c * 4] + values[c * 4 + 1] * values[c * 4 + 1] + values[c * 4 + 2] * values[c * 4 + 2]);
      if (len < minScale || len > maxScale) return null;
    }
    return ArTransform3D._(Float64List.fromList(values));
  }

  static const double minScale = 1e-4;
  static const double maxScale = 1e3;

  /// Translation, then rotation, then uniform scale: `M = T * R * S`, with `R = Ry(yaw) * Rx(pitch) * Rz(roll)` (degrees).
  /// Standard right-handed rotations: a positive yaw turns the model's +Z (its front) toward +X; a positive pitch tips that front
  /// DOWN (a nod); a positive roll turns +X toward +Y.
  factory ArTransform3D.fromTrs({
    ArVec3 position = ArVec3.zero,
    double yawDeg = 0,
    double pitchDeg = 0,
    double rollDeg = 0,
    double scale = 1,
  }) {
    final y = yawDeg * math.pi / 180;
    final p = pitchDeg * math.pi / 180;
    final r = rollDeg * math.pi / 180;
    final cy = math.cos(y), sy = math.sin(y);
    final cp = math.cos(p), sp = math.sin(p);
    final cr = math.cos(r), sr = math.sin(r);
    // Ry * Rx
    final a00 = cy, a01 = sy * sp, a02 = sy * cp;
    final a10 = 0.0, a11 = cp, a12 = -sp;
    final a20 = -sy, a21 = cy * sp, a22 = cy * cp;
    // (Ry*Rx) * Rz, Rz = [[cr,-sr,0],[sr,cr,0],[0,0,1]]
    final r00 = a00 * cr + a01 * sr, r01 = -a00 * sr + a01 * cr, r02 = a02;
    final r10 = a10 * cr + a11 * sr, r11 = -a10 * sr + a11 * cr, r12 = a12;
    final r20 = a20 * cr + a21 * sr, r21 = -a20 * sr + a21 * cr, r22 = a22;
    return ArTransform3D._(Float64List.fromList([
      r00 * scale, r10 * scale, r20 * scale, 0, //
      r01 * scale, r11 * scale, r21 * scale, 0,
      r02 * scale, r12 * scale, r22 * scale, 0,
      position.x, position.y, position.z, 1,
    ]));
  }

  ArVec3 get position => ArVec3(_m[12], _m[13], _m[14]);

  /// The uniform scale (the length of the first basis column).
  double get scale => _columnLength(0);

  double _columnLength(int c) => math.sqrt(_m[c * 4] * _m[c * 4] + _m[c * 4 + 1] * _m[c * 4 + 1] + _m[c * 4 + 2] * _m[c * 4 + 2]);

  /// The rotation part as a unit quaternion (scale removed).
  ArQuaternion get rotation {
    final s = scale;
    double r(int row, int col) => _m[col * 4 + row] / s;
    final m00 = r(0, 0), m01 = r(0, 1), m02 = r(0, 2);
    final m10 = r(1, 0), m11 = r(1, 1), m12 = r(1, 2);
    final m20 = r(2, 0), m21 = r(2, 1), m22 = r(2, 2);
    final trace = m00 + m11 + m22;
    double x, y, z, w;
    if (trace > 0) {
      final k = math.sqrt(trace + 1) * 2;
      w = 0.25 * k;
      x = (m21 - m12) / k;
      y = (m02 - m20) / k;
      z = (m10 - m01) / k;
    } else if (m00 > m11 && m00 > m22) {
      final k = math.sqrt(1 + m00 - m11 - m22) * 2;
      w = (m21 - m12) / k;
      x = 0.25 * k;
      y = (m01 + m10) / k;
      z = (m02 + m20) / k;
    } else if (m11 > m22) {
      final k = math.sqrt(1 + m11 - m00 - m22) * 2;
      w = (m02 - m20) / k;
      x = (m01 + m10) / k;
      y = 0.25 * k;
      z = (m12 + m21) / k;
    } else {
      final k = math.sqrt(1 + m22 - m00 - m11) * 2;
      w = (m10 - m01) / k;
      x = (m02 + m20) / k;
      y = (m12 + m21) / k;
      z = 0.25 * k;
    }
    final n = math.sqrt(x * x + y * y + z * z + w * w);
    return ArQuaternion(x / n, y / n, z / n, w / n);
  }

  /// `this * other` (apply [other] first).
  ArTransform3D multiply(ArTransform3D other) {
    final out = Float64List(16);
    for (var col = 0; col < 4; col++) {
      for (var row = 0; row < 4; row++) {
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          sum += _m[k * 4 + row] * other._m[col * 4 + k];
        }
        out[col * 4 + row] = sum;
      }
    }
    return ArTransform3D._(out);
  }

  @override
  bool operator ==(Object other) {
    if (other is! ArTransform3D) return false;
    for (var i = 0; i < 16; i++) {
      if (_m[i] != other._m[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_m);
}

/// What the renderer will eventually be fed by the tracker: the head pose of ONE tracked frame, in the renderer's units.
/// Phase 3 only DEFINES and DELIVERS this (a debug option feeds the real, unaligned pose); turning it into a hairstyle or
/// beard placement is phase 4. There is never invented data: a frame without a visible face or without a valid matrix
/// produces no input at all ([fromFrame] returns null).
class HeadPoseInput {
  const HeadPoseInput({
    required this.faceMatrixCm,
    required this.headTransform,
    required this.confidence,
    required this.timestampMs,
    required this.mirrored,
    required this.smoothed,
  });

  /// MediaPipe's facial transformation matrix exactly as tracked: canonical face (cm) to camera space (cm), column-major.
  final Float64List faceMatrixCm;

  /// The same pose in metres, ready for the renderer (rotation and scale unchanged, translation / 100).
  final ArTransform3D headTransform;

  ArVec3 get headPosition => headTransform.position;
  ArQuaternion get headRotation => headTransform.rotation;

  /// MediaPipe's Face Landmarker gives no per-face confidence, so this is null unless a future tracker provides one.
  final double? confidence;

  /// The camera frame's timestamp (the tracker's monotonic clock, ms).
  final int timestampMs;

  /// The preview is mirrored (front camera); the pose is in the un-mirrored image space.
  final bool mirrored;

  /// Whether this came from the smoothed or the raw channel.
  final bool smoothed;

  /// Converts [frame]'s pose into a renderer input, or null when there is no visible face or no valid matrix.
  static HeadPoseInput? fromFrame(FaceTrackingFrame frame, {bool smoothed = true}) {
    if (!frame.faceVisible) return null;
    final channel = smoothed ? frame.smoothed : frame.raw;
    final matrix = channel?.matrix;
    if (matrix == null || matrix.length != 16) return null;
    final metres = Float64List.fromList(matrix);
    metres[12] *= 0.01;
    metres[13] *= 0.01;
    metres[14] *= 0.01;
    final transform = ArTransform3D.tryFromMatrix(metres);
    if (transform == null) return null;
    return HeadPoseInput(
      faceMatrixCm: Float64List.fromList(matrix),
      headTransform: transform,
      confidence: frame.confidence,
      timestampMs: frame.timestampMs,
      mirrored: frame.mirrored,
      smoothed: smoothed,
    );
  }
}

/// The user-adjustable transform of the model in the debug screen, in metres / degrees.
class ModelAdjust {
  const ModelAdjust({this.x = 0, this.y = 0, this.z = defaultDistance, this.yaw = 0, this.pitch = 0, this.roll = 0, this.scale = 1});

  /// In front of the camera, so a head-sized model (about 16 cm wide) fills a good part of the view.
  static const double defaultDistance = -0.5;
  static const ModelAdjust defaults = ModelAdjust();

  final double x;
  final double y;
  final double z;
  final double yaw;
  final double pitch;
  final double roll;
  final double scale;

  ModelAdjust copyWith({double? x, double? y, double? z, double? yaw, double? pitch, double? roll, double? scale}) => ModelAdjust(
        x: x ?? this.x,
        y: y ?? this.y,
        z: z ?? this.z,
        yaw: yaw ?? this.yaw,
        pitch: pitch ?? this.pitch,
        roll: roll ?? this.roll,
        scale: scale ?? this.scale,
      );

  ArTransform3D toTransform() => ArTransform3D.fromTrs(position: ArVec3(x, y, z), yawDeg: yaw, pitchDeg: pitch, rollDeg: roll, scale: scale);

  @override
  bool operator ==(Object other) =>
      other is ModelAdjust && other.x == x && other.y == y && other.z == z && other.yaw == yaw && other.pitch == pitch && other.roll == roll && other.scale == scale;

  @override
  int get hashCode => Object.hash(x, y, z, yaw, pitch, roll, scale);
}
