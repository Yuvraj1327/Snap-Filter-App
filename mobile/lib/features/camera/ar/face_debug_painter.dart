import 'package:flutter/material.dart';

import '../domain/face_models.dart';
import 'face_coordinate_mapper.dart';

/// Developer diagnostic that draws what the tracker sees (box, landmarks,
/// contours, tracking id) on top of the preview. It is NOT an AR filter.
class FaceDebugPainter extends CustomPainter {
  FaceDebugPainter(this.frame);

  final FaceFrame frame;

  @override
  void paint(Canvas canvas, Size size) {
    if (frame.faces.isEmpty || frame.imageSize.isEmpty) return;
    final mapper = FaceCoordinateMapper(
      imageSize: frame.imageSize,
      viewSize: size,
      mirrored: frame.mirrored,
    );
    final box = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.greenAccent;
    final dot = Paint()..color = Colors.yellowAccent;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.cyanAccent.withValues(alpha: 0.8);

    for (final face in frame.faces) {
      canvas.drawRect(mapper.mapRect(face.boundingBox), box);
      for (final contour in face.contours) {
        if (contour.length < 2) continue;
        final path = Path()..moveTo(mapper.mapPoint(contour.first).dx, mapper.mapPoint(contour.first).dy);
        for (final p in contour.skip(1)) {
          final m = mapper.mapPoint(p);
          path.lineTo(m.dx, m.dy);
        }
        canvas.drawPath(path, line);
      }
      for (final p in face.points.values) {
        canvas.drawCircle(mapper.mapPoint(p), 4, dot);
      }
      if (face.trackingId != null) {
        final tp = TextPainter(
          text: TextSpan(
            text: 'id ${face.trackingId}',
            style: const TextStyle(color: Colors.greenAccent, fontSize: 12),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, mapper.mapRect(face.boundingBox).topLeft - const Offset(0, 16));
      }
    }
  }

  @override
  bool shouldRepaint(FaceDebugPainter old) => old.frame != frame;
}
