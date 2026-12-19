// A simple, original vector head used only to render thumbnails and QA previews of the overlays.
// It follows the same face template the overlays are drawn on (see art_kit.dart).
import 'dart:ui';

import 'art_kit.dart';

const _skin = Color(0xFFE2AE8A);
const _skinShade = Color(0xFFC48A66);

/// Draws the avatar in face units: origin = top centre of the face box.
void paintAvatar(Canvas canvas) {
  // Shoulders and neck.
  canvas.drawRRect(
    RRect.fromRectAndRadius(const Rect.fromLTRB(-170, 1050, 170, 1900), const Radius.circular(60)),
    Paint()..color = _skinShade,
  );
  canvas.drawOval(
    const Rect.fromLTRB(-620, 1560, 620, 2300),
    Paint()..color = const Color(0xFF39475C),
  );

  // Ears.
  for (final s in [-1.0, 1.0]) {
    canvas.drawOval(Rect.fromCenter(center: Offset(s * 505, 560), width: 95, height: 210), Paint()..color = _skinShade);
  }

  // Head.
  final right = [
    const Offset(0, -205), const Offset(250, -175), const Offset(430, -65), const Offset(500, 150), const Offset(500, 400),
    const Offset(470, 700), const Offset(400, 950), const Offset(280, 1170), const Offset(130, 1280), const Offset(0, 1300),
  ];
  final pts = [...right, ...mirrored(right).skip(1).take(right.length - 2)];
  final head = smoothPath(pts, closed: true);
  canvas.drawPath(
    head,
    Paint()
      ..shader = Gradient.radial(const Offset(-80, 450), 900, [_skin, Color.lerp(_skin, _skinShade, 0.6)!], [0.4, 1]),
  );

  // Eyebrows.
  final brow = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 30
    ..color = const Color(0xFF2B1C14);
  for (final s in [-1.0, 1.0]) {
    canvas.drawPath(
      smoothPath([Offset(s * 90, 425), Offset(s * 190, 398), Offset(s * 275, 418)]),
      brow,
    );
  }

  // Eyes.
  for (final s in [-1.0, 1.0]) {
    final c = Offset(s * 175, 520);
    canvas.drawOval(Rect.fromCenter(center: c, width: 150, height: 58), Paint()..color = const Color(0xFFF7F3EE));
    canvas.drawCircle(c, 27, Paint()..color = const Color(0xFF4A3322));
    canvas.drawCircle(c, 13, Paint()..color = const Color(0xFF120D0A));
    canvas.drawCircle(c.translate(8, -8), 5, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawPath(
      smoothPath([c.translate(-75, 4), c.translate(0, -34), c.translate(75, 4)]),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = const Color(0xFF3A261C),
    );
  }

  // Nose.
  final nose = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 12
    ..color = _skinShade;
  canvas.drawPath(smoothPath(const [Offset(-30, 560), Offset(-40, 720), Offset(-55, 830)]), nose);
  canvas.drawPath(smoothPath(const [Offset(-55, 835), Offset(0, 860), Offset(55, 835)]), nose..strokeWidth = 14);

  // Mouth.
  canvas.drawPath(
    smoothPath(const [Offset(-135, 1014), Offset(-60, 1000), Offset(0, 1004), Offset(60, 1000), Offset(135, 1014)]),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 22
      ..color = const Color(0xFFB4655C),
  );
  canvas.drawPath(
    smoothPath(const [Offset(-110, 1022), Offset(0, 1056), Offset(110, 1022)]),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 26
      ..color = const Color(0xFFC77A70),
  );
}
