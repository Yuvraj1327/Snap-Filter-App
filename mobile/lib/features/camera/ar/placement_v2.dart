import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../domain/face_models.dart';
import '../domain/filter_placement.dart';
import 'one_euro_filter.dart';
import 'overlay_placement.dart' show faceAngle;

// Where a filter's anchor goes on the face, in face-box heights. Measured on the 15 bundled filters
// (see docs/FILTER_AUTOPLACEMENT.md); mirrored in backend/app/services/filter_placement.py.
const double hairlineBelowBoxTop = 0.085;
const double beardTopBelowNose = 0.05;
const double noseYInBox = 0.65;

/// How strongly a beard's left/right edges are pulled towards the tracked jaw line (0 = never,
/// 1 = exactly). Deliberately small: unverified on a physical device.
const double jawFitStrength = 0.35;
const double _jawFitMin = 0.92;
const double _jawFitMax = 1.08;
const double _beardWiderThanJaw = 1.08;
const int profileRows = 8;

/// Everything that moves a placed picture from frame to frame (camera-image pixels / radians).
/// Smoothed with [PlacementSmoother] and interpolated between tracker updates by [lerp].
class PlacementParams {
  const PlacementParams({
    required this.anchor,
    required this.width,
    required this.angle,
    this.yaw = 0,
    this.pitch = 0,
    this.faceWidth = 0,
    this.rowScale = const [],
  });

  /// Where the picture's anchor point lands.
  final Offset anchor;

  /// Width of the whole picture drawn flat (frontal), before yaw is applied.
  final double width;

  /// Head roll, clockwise on screen.
  final double angle;

  /// Head turn, signed in image space: positive = the face looks towards the image's right.
  final double yaw;

  /// Head nod magnitude (the sign is not needed: both directions foreshorten the same way).
  final double pitch;

  /// Estimated frontal width of the face: the head's width for the yaw wrap.
  final double faceWidth;

  /// Per-row horizontal scale that follows the jaw ([profileRows] entries) or empty.
  final List<double> rowScale;

  static PlacementParams lerp(PlacementParams a, PlacementParams b, double t) => PlacementParams(
        anchor: Offset.lerp(a.anchor, b.anchor, t)!,
        width: lerpDouble(a.width, b.width, t)!,
        angle: lerpDouble(a.angle, b.angle, t)!,
        yaw: lerpDouble(a.yaw, b.yaw, t)!,
        pitch: lerpDouble(a.pitch, b.pitch, t)!,
        faceWidth: lerpDouble(a.faceWidth, b.faceWidth, t)!,
        rowScale: (a.rowScale.length == b.rowScale.length && b.rowScale.isNotEmpty)
            ? [for (var i = 0; i < b.rowScale.length; i++) lerpDouble(a.rowScale[i], b.rowScale[i], t)!]
            : b.rowScale,
      );

  @override
  bool operator ==(Object other) =>
      other is PlacementParams &&
      other.anchor == anchor &&
      other.width == width &&
      other.angle == angle &&
      other.yaw == yaw &&
      other.pitch == pitch &&
      other.faceWidth == faceWidth &&
      _sameList(other.rowScale, rowScale);

  @override
  int get hashCode => Object.hash(anchor, width, angle, yaw, pitch, faceWidth, Object.hashAll(rowScale));

  static bool _sameList(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Fraction of the face box that is inside the camera image (1 = fully in view).
double visibleFraction(TrackedFace face, Size imageSize) {
  final box = face.boundingBox;
  final area = box.width * box.height;
  if (area <= 0) return 0;
  final inside = box.intersect(Offset.zero & imageSize);
  if (inside.isEmpty) return 0;
  return (inside.width * inside.height / area).clamp(0.0, 1.0);
}

/// Head turn in radians, signed in image space (positive = turned towards the image's right).
///
/// The size comes from the tracker's yaw angle; the SIGN comes from where the nose sits between the
/// eyes, which needs no assumption about how a tracker signs its angle or about mirroring.
double signedYaw(TrackedFace face) {
  final l = face.points[FacePoint.leftEye];
  final r = face.points[FacePoint.rightEye];
  final nose = face.points[FacePoint.noseBase];
  double? lateral; // nose offset from the eye midpoint, in eye distances; +: nose right of the eyes
  if (l != null && r != null && nose != null) {
    final eyeDist = (l - r).distance;
    if (eyeDist > 1) lateral = (nose.dx - (l.dx + r.dx) / 2) / eyeDist;
  }
  final reported = face.headYaw;
  double magnitude;
  if (reported != null) {
    magnitude = reported.abs() * math.pi / 180;
  } else if (lateral != null) {
    magnitude = math.asin((lateral.abs() / 0.55).clamp(0.0, 0.95).toDouble());
  } else {
    return 0;
  }
  magnitude = magnitude.clamp(0.0, 1.05).toDouble(); // beyond ~60 degrees a flat picture means nothing
  if (lateral == null || lateral.abs() < 0.01) return 0; // no side to pick: stay frontal
  return lateral > 0 ? magnitude : -magnitude;
}

/// Width of the polyline [oval] (a closed outline) on the horizontal line at [y], or null if the line
/// misses it.
double? ovalWidthAt(List<Offset> oval, double y) {
  var minX = double.infinity;
  var maxX = -double.infinity;
  for (var i = 0; i < oval.length; i++) {
    final a = oval[i];
    final b = oval[(i + 1) % oval.length];
    if ((a.dy <= y && b.dy > y) || (b.dy <= y && a.dy > y)) {
      final x = a.dx + (y - a.dy) / (b.dy - a.dy) * (b.dx - a.dx);
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
    }
  }
  return maxX > minX ? maxX - minX : null;
}

Offset _rotate(Offset v, double angle) {
  final c = math.cos(angle);
  final s = math.sin(angle);
  return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
}

/// Places a picture with automatic [placement] metadata on [face].
///
/// Landmark-based, not just the face box: the anchor goes to the forehead (hair) or under the nose
/// (beard); the width follows the face's frontal width, corrected for head turn; roll comes from the
/// eye line; yaw and pitch feed the mesh warp ([buildOverlayMesh]); a beard's rows follow the tracked
/// face outline when there is one.
PlacementParams placeFromMetadata(TrackedFace face, FilterPlacement placement) {
  final box = face.boundingBox;
  final angle = faceAngle(face);
  final pivot = box.center;
  final yaw = signedYaw(face);
  // The box narrows when the head turns: undo that to get the face's real (frontal) width.
  final faceWidth = box.width / math.cos(yaw.abs() * 0.85).clamp(0.62, 1.0).toDouble();

  final Offset base;
  switch (placement.kind) {
    case PlacementKind.hair:
      base = Offset(box.center.dx, box.top + hairlineBelowBoxTop * box.height);
    case PlacementKind.beard:
      final nose = face.points[FacePoint.noseBase];
      final left = face.points[FacePoint.leftMouth];
      final right = face.points[FacePoint.rightMouth];
      final noseY = nose?.dy ?? box.top + noseYInBox * box.height;
      final x = (left != null && right != null) ? (left.dx + right.dx) / 2 : box.center.dx;
      base = Offset(x, noseY + beardTopBelowNose * box.height);
  }
  // Tilt about the middle of the face, like the head itself.
  final anchor = pivot + _rotate(base - pivot, angle);
  final width = faceWidth * placement.target / placement.refW;
  final pitch = ((face.headPitch ?? 0).abs() * math.pi / 180).clamp(0.0, 0.7).toDouble();

  return PlacementParams(
    anchor: anchor,
    width: width,
    angle: angle,
    yaw: yaw,
    pitch: pitch,
    faceWidth: faceWidth,
    rowScale: placement.kind == PlacementKind.beard ? _jawRowScale(face, placement, base, width, angle) : const [],
  );
}

/// For each of the beard's [profileRows] rows: how much to stretch it sideways so its edge meets the
/// tracked jaw line. Empty (no fitting) without a face outline, for strongly rolled heads, or without
/// the picture's profile. Always within [_jawFitMin]..[_jawFitMax] and only [jawFitStrength] of the way.
List<double> _jawRowScale(TrackedFace face, FilterPlacement p, Offset base, double width, double angle) {
  final oval = face.faceOval;
  if (oval.length < 12 || p.profile.length != profileRows || angle.abs() > 0.35) return const [];
  final height = width * p.aspect;
  final out = <double>[];
  for (var i = 0; i < profileRows; i++) {
    final row = p.profile[i];
    final y = base.dy + ((i + 0.5) / profileRows - p.anchor.dy) * height;
    final faceW = ovalWidthAt(oval, y);
    if (row == null || faceW == null) {
      out.add(1);
      continue;
    }
    final beardW = (row.x1 - row.x0) * width;
    final wanted = (faceW * _beardWiderThanJaw / beardW).clamp(_jawFitMin, _jawFitMax).toDouble();
    out.add(1 + (wanted - 1) * jawFitStrength);
  }
  return out;
}

/// A grid of triangles that carries the picture onto the face. Positions are in camera-image pixels,
/// [uv] in picture pixels' fractions (0..1).
class OverlayMesh {
  OverlayMesh(this.positions, this.uv, this.indices, this.cols, this.rows);

  final List<Offset> positions;
  final List<Offset> uv;
  final Uint16List indices;
  final int cols;
  final int rows;

  /// Bounding box of the mesh (camera-image pixels).
  Rect get bounds {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    for (final p in positions) {
      l = math.min(l, p.dx);
      t = math.min(t, p.dy);
      r = math.max(r, p.dx);
      b = math.max(b, p.dy);
    }
    return Rect.fromLTRB(l, t, r, b);
  }
}

/// Builds the warp mesh for [params].
///
/// Frontal (yaw 0, pitch 0, no jaw rows) the mesh is the flat picture, scaled and rolled: exactly the
/// layout the backend previews. With head turn the picture is wrapped around a cylinder the width of
/// the face: points on the side turned away foreshorten, the picture shifts the way the skull does, and
/// parts wider than the head stay in the silhouette plane. This is an approximation of a head turn for
/// a flat picture, not 3D reconstruction: it holds up to roughly 30-40 degrees.
OverlayMesh buildOverlayMesh(PlacementParams params, FilterPlacement p, {int cols = 10, int rows = 8}) {
  final sy = math.cos(params.pitch.clamp(0.0, 0.7).toDouble() * 0.5);
  final width = params.width;
  final height = width * p.aspect * sy;
  final radius = math.max(params.faceWidth / 2, 1.0);
  final sinY = math.sin(params.yaw);
  final cosY = math.cos(params.yaw);
  final positions = <Offset>[];
  final uv = <Offset>[];
  for (var j = 0; j <= rows; j++) {
    final v = j / rows;
    var rowScale = 1.0;
    if (params.rowScale.length == profileRows) {
      final f = (v * profileRows - 0.5).clamp(0.0, profileRows - 1.0).toDouble();
      final lo = f.floor();
      final hi = math.min(lo + 1, profileRows - 1);
      rowScale = params.rowScale[lo] + (params.rowScale[hi] - params.rowScale[lo]) * (f - lo);
    }
    for (var i = 0; i <= cols; i++) {
      final u = i / cols;
      final lx = (u - p.anchor.dx) * width * rowScale;
      final ly = (v - p.anchor.dy) * height;
      final depth = lx.abs() < radius ? radius * math.sqrt(1 - math.pow(lx / radius, 2)) : 0.0;
      final dx = lx * cosY + (depth - radius) * sinY;
      positions.add(params.anchor + _rotate(Offset(dx, ly), params.angle));
      uv.add(Offset(u, v));
    }
  }
  final indices = <int>[];
  final stride = cols + 1;
  for (var j = 0; j < rows; j++) {
    for (var i = 0; i < cols; i++) {
      final a = j * stride + i;
      indices.addAll([a, a + 1, a + stride, a + 1, a + stride + 1, a + stride]);
    }
  }
  return OverlayMesh(positions, uv, Uint16List.fromList(indices), cols, rows);
}

/// Smooths [PlacementParams] over time with One Euro filters, so a still face does not shimmer and a
/// moving one does not lag. Positions are filtered in units of the image height.
class PlacementSmoother {
  PlacementSmoother();

  final _ax = OneEuroFilter(minCutoff: 1.2, beta: 5);
  final _ay = OneEuroFilter(minCutoff: 1.2, beta: 5);
  final _w = OneEuroFilter(minCutoff: 0.8, beta: 3);
  final _angle = OneEuroFilter(minCutoff: 1.0, beta: 1.5);
  final _yaw = OneEuroFilter(minCutoff: 1.0, beta: 1.0);
  final _pitch = OneEuroFilter(minCutoff: 1.0, beta: 1.0);
  final _fw = OneEuroFilter(minCutoff: 0.8, beta: 3);
  final List<OneEuroFilter> _rows = [for (var i = 0; i < profileRows; i++) OneEuroFilter(minCutoff: 0.8, beta: 0)];
  double _lastAngle = 0;

  PlacementParams smooth(PlacementParams raw, double t, double unit) {
    // Keep the roll angle continuous across the +-pi wrap.
    var angle = raw.angle;
    while (angle - _lastAngle > math.pi) {
      angle -= 2 * math.pi;
    }
    while (angle - _lastAngle < -math.pi) {
      angle += 2 * math.pi;
    }
    _lastAngle = angle;
    return PlacementParams(
      anchor: Offset(_ax.filter(raw.anchor.dx / unit, t) * unit, _ay.filter(raw.anchor.dy / unit, t) * unit),
      width: _w.filter(raw.width / unit, t) * unit,
      angle: _angle.filter(angle, t),
      yaw: _yaw.filter(raw.yaw, t),
      pitch: _pitch.filter(raw.pitch, t),
      faceWidth: _fw.filter(raw.faceWidth / unit, t) * unit,
      rowScale: raw.rowScale.length == profileRows
          ? [for (var i = 0; i < profileRows; i++) _rows[i].filter(raw.rowScale[i], t)]
          : const [],
    );
  }

  void reset() {
    for (final f in [_ax, _ay, _w, _angle, _yaw, _pitch, _fw, ..._rows]) {
      f.reset();
    }
    _lastAngle = 0;
  }
}
