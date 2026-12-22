import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../camera/ar/face_coordinate_mapper.dart';
import '../domain/face_mesh_connections.dart';
import '../domain/face_tracking_models.dart';

/// Which parts of the face the debug view draws.
class FaceOverlayOptions {
  const FaceOverlayOptions({this.points = true, this.outline = true, this.features = true, this.jawAndCheeks = true, this.axes = true});

  final bool points;
  final bool outline;
  final bool features;
  final bool jawAndCheeks;
  final bool axes;
}

/// Development-only overlay: draws what MediaPipe tracks on top of the camera preview. It is NOT an AR filter.
///
/// [channel] is the raw or the smoothed output of one frame; the landmarks are normalised over the upright, un-mirrored image,
/// so they are mapped to the (cover-fitted) preview with [FaceCoordinateMapper], mirrored for the front camera.
class FaceTrackingPainter extends CustomPainter {
  FaceTrackingPainter({required this.frame, required this.channel, this.options = const FaceOverlayOptions()});

  final FaceTrackingFrame frame;
  final FaceChannel channel;
  final FaceOverlayOptions options;

  @override
  void paint(Canvas canvas, Size size) {
    final data = channel.landmarkData;
    if (data == null || data.isEmpty || size.isEmpty) return;
    final mapper = FaceCoordinateMapper(imageSize: frame.imageSize, viewSize: size, mirrored: frame.mirrored);
    final count = channel.landmarkCount;
    Offset pt(int i) => mapper.mapPoint(Offset(data[i * 3] * frame.width, data[i * 3 + 1] * frame.height));

    void edges(List<int> pairs, Paint paint) {
      for (var i = 0; i + 1 < pairs.length; i += 2) {
        final a = pairs[i];
        final b = pairs[i + 1];
        if (a < count && b < count) canvas.drawLine(pt(a), pt(b), paint);
      }
    }

    Paint stroke(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..color = c;

    if (options.points) {
      final dot = Paint()..color = Colors.white.withValues(alpha: 0.55);
      for (var i = 0; i < count; i++) {
        canvas.drawCircle(pt(i), 1.1, dot);
      }
    }
    if (options.outline) edges(FaceMeshConnections.faceOval, stroke(Colors.greenAccent, 2));
    if (options.features) {
      edges(FaceMeshConnections.leftEye, stroke(Colors.cyanAccent, 1.6));
      edges(FaceMeshConnections.rightEye, stroke(Colors.cyanAccent, 1.6));
      edges(FaceMeshConnections.leftEyebrow, stroke(Colors.lightBlueAccent, 1.6));
      edges(FaceMeshConnections.rightEyebrow, stroke(Colors.lightBlueAccent, 1.6));
      edges(FaceMeshConnections.leftIris, stroke(Colors.yellowAccent, 1.4));
      edges(FaceMeshConnections.rightIris, stroke(Colors.yellowAccent, 1.4));
      edges(FaceMeshConnections.lips, stroke(Colors.pinkAccent, 1.8));
      edges(FaceMeshConnections.noseBridge, stroke(Colors.orangeAccent, 1.8));
    }
    if (options.jawAndCheeks) {
      edges(FaceMeshConnections.jawline, stroke(Colors.deepOrangeAccent, 3));
      final cheek = Paint()..color = Colors.purpleAccent;
      for (final i in FaceMeshConnections.cheekPoints) {
        if (i < count) canvas.drawCircle(pt(i), 4, cheek);
      }
    }
    final matrix = channel.matrix;
    if (options.axes && matrix != null && FaceMeshConnections.noseTip < count) {
      _axes(canvas, mapper, pt(FaceMeshConnections.noseTip), matrix);
    }
  }

  /// Head-pose axes at the nose tip from the matrix columns: X red, Y green, Z (out of the face) blue. A 2D projection of the
  /// rotation only (no perspective), drawn in un-mirrored image directions and mirrored for display like everything else.
  void _axes(Canvas canvas, FaceCoordinateMapper mapper, Offset origin, List<double> m) {
    final scale = math.sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]);
    if (scale <= 0) return;
    const length = 70.0;
    final flip = frame.mirrored ? -1.0 : 1.0;
    void axis(int col, Color color) {
      final dx = m[col * 4] / scale * flip;
      final dy = -m[col * 4 + 1] / scale; // camera +Y is up, screen +Y is down
      canvas.drawLine(
        origin,
        origin + Offset(dx, dy) * length,
        Paint()
          ..color = color
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }

    axis(0, Colors.redAccent);
    axis(1, Colors.greenAccent);
    axis(2, Colors.blueAccent);
  }

  @override
  bool shouldRepaint(FaceTrackingPainter old) =>
      !identical(old.channel, channel) || !identical(old.frame, frame) || old.options != options;
}
