// The 10 original hairstyle overlays. Coordinates are "face units" (see art_kit.dart): x from the face
// centre, y from the top of the face box. The forehead hairline of a typical face is near y = +100,
// the eyebrows near y = +400, the ears near y = +450..+750.
import 'dart:math' as math;
import 'dart:ui';

import 'art_kit.dart';

const _p = Offset.new;

/// Builds a left/right symmetric hair silhouette from the right half.
/// [outerRight] runs top -> bottom, [innerRight] runs bottom -> top (ending at the centre line).
Path _symmetric(
  ArtCanvas c,
  List<Offset> outerRight,
  List<Offset> innerRight, {
  List<Offset> bottomRight = const [],
}) {
  final outer = [...mirrored(outerRight), ...outerRight.skip(1)];
  final inner = [...innerRight, ...mirrored(innerRight).skip(1)];
  return ringPath(
    toCanvas(c, outer),
    toCanvas(c, inner),
    bottomRight: toCanvas(c, bottomRight),
    bottomLeft: toCanvas(c, mirrored(bottomRight)),
  );
}

Path _hairline(ArtCanvas c, List<Offset> innerRight, {int skipBottom = 2}) {
  final pts = [...innerRight.skip(skipBottom), ...mirrored(innerRight.skip(skipBottom).toList()).skip(1)];
  return smoothPath(toCanvas(c, pts));
}

Offset _cv(ArtCanvas c, Offset face) => c.at(face.dx, face.dy);

// ------------------------------------------------------------------ 1 Classic Short

void paintClassicShort(Canvas canvas, ArtCanvas c) {
  final inner = [_p(468, 416), _p(466, 330), _p(445, 250), _p(395, 190), _p(300, 142), _p(150, 112), _p(0, 104)];
  final mass = _symmetric(c, [
    _p(0, -235), _p(190, -220), _p(370, -140), _p(490, 0), _p(540, 140), _p(552, 290), _p(545, 416),
  ], inner);
  paintHairMass(
    canvas, mass, darkBrown,
    flow: radialFrom(_cv(c, _p(0, -40)), downBias: 0.25),
    strands: 900, seed: 11,
    highlights: [highlight(toCanvas(c, [_p(-310, -110), _p(-120, -185), _p(110, -185), _p(300, -105)]))],
    highlightAlpha: 0.38,
    feather: _hairline(c, inner),
  );
}

// ------------------------------------------------------------------ 2 Textured Crop

void paintTexturedCrop(Canvas canvas, ArtCanvas c) {
  final outerRight = [_p(0, -215), _p(200, -205), _p(380, -135), _p(495, 0), _p(540, 140), _p(552, 290), _p(545, 416)];
  final sideInner = [_p(468, 416), _p(466, 330), _p(445, 250), _p(405, 205)];
  final outer = [...mirrored(outerRight), ...outerRight.skip(1)];
  final path = Path();
  addSmooth(path, toCanvas(c, outer), startWithMove: true);
  addSmooth(path, toCanvas(c, sideInner));
  // Choppy, uneven fringe: pointed locks of different lengths.
  final rng = seeded(5);
  final fringe = <Offset>[];
  for (var x = 385.0; x >= -385; x -= 70) {
    final tip = 175 + rng.nextDouble() * 55 - (x.abs() / 385) * 25;
    fringe..add(_p(x, tip))..add(_p(x - 35, 112 + rng.nextDouble() * 20));
  }
  for (final f in fringe) {
    final q = _cv(c, f);
    path.lineTo(q.dx, q.dy);
  }
  addSmooth(path, toCanvas(c, mirrored(sideInner)));
  path.close();
  paintHairMass(
    canvas, path, blackHair,
    flow: (p) => Offset((p.dx - c.originX) * 0.0016 + 0.15, 1),
    strands: 1000, strandLength: 80, strandWidth: 3.4, seed: 21,
    highlights: [
      highlight(toCanvas(c, [_p(-330, -60), _p(-150, -160), _p(80, -170), _p(290, -90)])),
      highlight(toCanvas(c, [_p(-260, 40), _p(-60, -30), _p(160, -20)])),
    ],
    highlightAlpha: 0.32,
  );
}

// ------------------------------------------------------------------ 3 Side Part

void paintSidePart(Canvas canvas, ArtCanvas c) {
  final outer = <Offset>[
    _p(-545, 416), _p(-552, 290), _p(-540, 140), _p(-490, 0), _p(-380, -140), _p(-190, -225), _p(40, -245),
    _p(260, -215), _p(420, -120), _p(515, 20), _p(552, 170), _p(560, 300), _p(548, 416),
  ];
  final inner = <Offset>[
    _p(468, 416), _p(466, 340), _p(450, 285), _p(405, 245), _p(320, 232), _p(215, 190), _p(80, 130), _p(-110, 86),
    _p(-175, 72), _p(-255, 100), _p(-345, 150), _p(-418, 215), _p(-452, 290), _p(-468, 360), _p(-468, 416),
  ];
  final mass = ringPath(toCanvas(c, outer), toCanvas(c, inner));
  final partX = c.originX - 175;
  paintHairMass(
    canvas, mass, chestnut,
    flow: (p) => p.dx > partX ? const Offset(1, 0.42) : const Offset(-0.9, 0.7),
    strands: 1000, seed: 31,
    highlights: [
      highlight(toCanvas(c, [_p(-120, -190), _p(110, -200), _p(330, -130), _p(470, 20)])),
      highlight(toCanvas(c, [_p(-380, -40), _p(-300, -150), _p(-190, -195)])),
    ],
    highlightAlpha: 0.42,
    feather: smoothPath(toCanvas(c, inner.skip(3).toList())),
  );
  // The parting line: a thin strip of scalp.
  canvas.drawPath(
    smoothPath(toCanvas(c, [_p(-175, 78), _p(-190, -20), _p(-175, -110), _p(-140, -205)])),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 9
      ..color = const Color(0xFFC79A7B).withValues(alpha: 0.75),
  );
}

// ------------------------------------------------------------------ 4 Modern Quiff

void paintModernQuiff(Canvas canvas, ArtCanvas c) {
  final inner = [_p(468, 416), _p(466, 330), _p(445, 250), _p(395, 190), _p(300, 142), _p(150, 108), _p(0, 98)];
  final mass = _symmetric(c, [
    _p(0, -470), _p(160, -455), _p(300, -385), _p(410, -265), _p(490, -110), _p(535, 60), _p(550, 230), _p(545, 416),
  ], inner);
  paintHairMass(
    canvas, mass, darkBrown,
    flow: (p) => Offset((p.dx - c.originX) * 0.0007, -1),
    strands: 1100, strandLength: 150, seed: 41,
    highlights: [
      highlight(toCanvas(c, [_p(-360, -110), _p(-300, -300), _p(-120, -410), _p(100, -420)])),
      highlight(toCanvas(c, [_p(-200, -60), _p(-130, -250), _p(40, -340), _p(210, -330)])),
      highlight(toCanvas(c, [_p(280, -60), _p(300, -220), _p(220, -330)])),
    ],
    highlightAlpha: 0.5,
    feather: _hairline(c, inner),
  );
}

// ------------------------------------------------------------------ 5 Pompadour

void paintPompadour(Canvas canvas, ArtCanvas c) {
  final inner = [_p(440, 416), _p(440, 330), _p(430, 262), _p(390, 205), _p(300, 150), _p(150, 114), _p(0, 104)];
  final mass = _symmetric(c, [
    _p(0, -610), _p(200, -600), _p(380, -525), _p(510, -395), _p(572, -225), _p(562, -60), _p(528, 120), _p(505, 280),
    _p(498, 416),
  ], inner);
  paintHairMass(
    canvas, mass, blackHair,
    flow: (p) => Offset((p.dx - c.originX) * 0.0009, -1),
    strands: 1300, strandLength: 170, strandWidth: 3.4, seed: 51,
    highlights: [
      highlight(toCanvas(c, [_p(-420, -140), _p(-380, -380), _p(-200, -545), _p(60, -570)])),
      highlight(toCanvas(c, [_p(-250, -40), _p(-210, -300), _p(-60, -470), _p(160, -490)])),
      highlight(toCanvas(c, [_p(60, -20), _p(100, -250), _p(210, -420)])),
      highlight(toCanvas(c, [_p(330, -40), _p(380, -250), _p(310, -430)])),
    ],
    highlightAlpha: 0.62,
    feather: _hairline(c, inner),
  );
}

// ------------------------------------------------------------------ 6 Undercut

void paintUndercut(Canvas canvas, ArtCanvas c) {
  // Closely shaved sides: only stubble, fading downward. Drawn first, under the long top.
  final skinFade = <Path>[
    for (final side in [-1.0, 1.0])
      polyPath(toCanvas(c, [
        _p(side * 430, 180), _p(side * 548, 180), _p(side * 552, 416), _p(side * 470, 416), _p(side * 440, 300),
      ])),
  ];
  for (final region in skinFade) {
    canvas.save();
    canvas.drawPath(
      region,
      Paint()..shader = Gradient.linear(region.getBounds().topCenter, region.getBounds().bottomCenter, [
        const Color(0xFF1B1411).withValues(alpha: 0.42),
        const Color(0xFF1B1411).withValues(alpha: 0.0),
      ]),
    );
    stipple(
      canvas, region, const Color(0xFF14100E),
      count: 900, minRadius: 1.4, maxRadius: 2.8, seed: 61 + region.getBounds().left.round(),
      density: (p) => (1 - ((p.dy - region.getBounds().top) / region.getBounds().height)).clamp(0.05, 1.0),
    );
    canvas.restore();
  }

  final outer = <Offset>[
    _p(-525, 190), _p(-532, 60), _p(-490, -80), _p(-380, -190), _p(-190, -258), _p(60, -275), _p(270, -235),
    _p(430, -145), _p(520, -10), _p(538, 100), _p(528, 190),
  ];
  final front = <Offset>[_p(440, 190), _p(430, 168), _p(385, 148), _p(285, 118), _p(150, 94), _p(0, 85), _p(-150, 92),
    _p(-285, 118), _p(-385, 148), _p(-430, 168), _p(-440, 190)];
  final mass = ringPath(toCanvas(c, outer), toCanvas(c, front));
  paintHairMass(
    canvas, mass, darkBrown,
    flow: (p) => const Offset(1, -0.55),
    strands: 1000, strandLength: 150, seed: 62,
    highlights: [
      highlight(toCanvas(c, [_p(-420, -60), _p(-250, -190), _p(0, -230), _p(260, -170)])),
      highlight(toCanvas(c, [_p(-300, 60), _p(-80, -40), _p(200, -60), _p(400, 20)])),
    ],
    highlightAlpha: 0.45,
    feather: smoothPath(toCanvas(c, front.skip(1).take(9).toList())),
  );
}

// ------------------------------------------------------------------ 7 Slick Back

void paintSlickBack(Canvas canvas, ArtCanvas c) {
  final inner = [_p(466, 416), _p(464, 330), _p(440, 240), _p(380, 150), _p(280, 76), _p(150, 36), _p(0, 22)];
  final mass = _symmetric(c, [
    _p(0, -205), _p(210, -195), _p(380, -125), _p(490, 0), _p(535, 130), _p(548, 280), _p(542, 416),
  ], inner);
  final lines = [
    for (final k in [-300.0, -190.0, -85.0, 0.0, 85.0, 190.0, 300.0])
      highlight(toCanvas(c, [_p(k * 1.05, 60), _p(k * 1.0, -60), _p(k * 0.85, -140), _p(k * 0.6, -190)])),
  ];
  paintHairMass(
    canvas, mass, blackHair,
    flow: (p) => Offset(-(p.dx - c.originX) * 0.0011, -1),
    strands: 1200, strandLength: 150, strandWidth: 2.6, seed: 71,
    highlights: lines,
    highlightAlpha: 0.42,
    feather: _hairline(c, inner),
    featherSigma: 8,
  );
}

// ------------------------------------------------------------------ 8 Curly Top

void paintCurlyTop(Canvas canvas, ArtCanvas c) {
  final rng = seeded(81);
  // Short, tight sides under the curls.
  final sides = _symmetric(c, [
    _p(0, -120), _p(200, -105), _p(380, -40), _p(492, 80), _p(538, 200), _p(546, 310), _p(540, 416),
  ], [_p(468, 416), _p(466, 340), _p(450, 270), _p(420, 215), _p(300, 150), _p(0, 124)]);
  paintHairMass(
    canvas, sides, auburn,
    flow: radialFrom(_cv(c, _p(0, -60)), downBias: 0.3),
    strands: 400, strandLength: 60, seed: 82,
    feather: _hairline(c, [_p(468, 416), _p(466, 340), _p(450, 270), _p(420, 215), _p(300, 150), _p(0, 124)]),
  );

  // Solid dome under the curls so no gaps show through.
  final domeRect = Rect.fromCenter(center: _cv(c, _p(0, -70)), width: 1000, height: 560);
  canvas.drawOval(
    domeRect,
    Paint()..shader = Gradient.radial(domeRect.center.translate(-100, -120), 520, [auburn.mid, auburn.dark], [0.2, 1]),
  );

  final curls = <({Offset pos, double r})>[];
  void ring(double scale, int n, double r, double yShift) {
    for (var i = 0; i < n; i++) {
      final a = math.pi * (1.02 + 0.96 * i / (n - 1)); // left, over the top, right
      final jitter = 1 + (rng.nextDouble() - 0.5) * 0.12;
      curls.add((
        pos: _cv(c, _p(math.cos(a) * 505 * scale * jitter, yShift + math.sin(a) * 330 * scale * jitter + 45)),
        r: r * (0.88 + rng.nextDouble() * 0.28),
      ));
    }
  }

  ring(1.0, 26, 72, -50);
  ring(0.8, 20, 72, -85);
  ring(0.58, 14, 72, -120);
  // Fill the dome with a jittered lattice of curls.
  for (var y = -300.0; y <= 40; y += 62) {
    for (var x = -420.0; x <= 420; x += 70) {
      final nx = x / 470, ny = (y + 110) / 230;
      if (nx * nx + ny * ny > 1) continue;
      curls.add((pos: _cv(c, _p(x + (rng.nextDouble() - 0.5) * 30, y + (rng.nextDouble() - 0.5) * 30)), r: 62 + rng.nextDouble() * 18));
    }
  }
  // Fringe curls along the front hairline.
  for (var x = -400.0; x <= 400; x += 58) {
    curls.add((pos: _cv(c, _p(x, 150 - (x.abs() / 390) * 40 + rng.nextDouble() * 30)), r: 52 + rng.nextDouble() * 18));
  }
  curls.sort((a, b) => a.pos.dy.compareTo(b.pos.dy));
  for (final curl in curls) {
    final rect = Rect.fromCircle(center: curl.pos, radius: curl.r);
    canvas.drawCircle(
      curl.pos, curl.r,
      Paint()..shader = Gradient.radial(curl.pos.translate(-curl.r * 0.3, -curl.r * 0.35), curl.r * 1.25,
          [auburn.light, auburn.mid, auburn.dark], [0, 0.55, 1]),
    );
    final swirl = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5
      ..color = auburn.dark.withValues(alpha: 0.65);
    canvas.drawArc(rect.deflate(curl.r * 0.28), rng.nextDouble() * 6, 4.2, false, swirl);
    canvas.drawArc(rect.deflate(curl.r * 0.58), rng.nextDouble() * 6, 3.6, false, swirl);
    canvas.drawArc(
      rect.deflate(curl.r * 0.2),
      3.7,
      1.1,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5
        ..color = auburn.shine.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
  }
}

// ------------------------------------------------------------------ 9 Wavy Medium

void paintWavyMedium(Canvas canvas, ArtCanvas c) {
  double wave(double y, double amp, double period) => amp * math.sin(y / period);
  final outerRight = <Offset>[_p(0, -270), _p(230, -245), _p(420, -150), _p(545, 30)];
  for (var y = 180.0; y <= 806; y += 42) {
    outerRight.add(_p(590 + (y - 180) * 0.07 + wave(y - 180, 30, 52), y));
  }
  final innerRight = <Offset>[];
  for (var y = 806.0; y >= 340; y -= 46) {
    innerRight.add(_p(452 + wave(y, 16, 48) + (y > 650 ? 0 : (650 - y) * 0.05), y));
  }
  innerRight.addAll([_p(425, 290), _p(345, 215), _p(225, 158), _p(115, 122), _p(40, 105), _p(0, 100)]);
  final mass = _symmetric(c, outerRight, innerRight);
  final crown = _cv(c, _p(0, -150));
  paintHairMass(
    canvas, mass, chestnut,
    flow: (p) {
      if (p.dy < c.originY + 230) return radialFrom(crown, downBias: 0.5)(p);
      return Offset(0.5 * math.sin(p.dy / 46) + ((p.dx - c.originX) > 0 ? 0.1 : -0.1), 1);
    },
    strands: 1500, strandLength: 150, seed: 91,
    highlights: [
      highlight(toCanvas(c, [_p(-420, -60), _p(-250, -180), _p(30, -215), _p(280, -170)])),
      highlight(toCanvas(c, [for (var y = 250.0; y < 780; y += 40) _p(-535 + wave(y, 26, 52) * 0.9, y)])),
      highlight(toCanvas(c, [for (var y = 250.0; y < 780; y += 40) _p(535 + wave(y, 26, 52) * 0.9, y)])),
    ],
    highlightAlpha: 0.38,
    feather: smoothPath(toCanvas(c, [_p(425, 290), _p(345, 215), _p(225, 158), _p(115, 122), _p(0, 100), _p(-115, 122), _p(-225, 158), _p(-345, 215), _p(-425, 290)])),
  );
  canvas.drawPath(
    smoothPath(toCanvas(c, [_p(0, 104), _p(0, -40), _p(0, -170)])),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFC79A7B).withValues(alpha: 0.65),
  );
}

// ------------------------------------------------------------------ 10 Long Layered

void paintLongLayered(Canvas canvas, ArtCanvas c) {
  final outerRight = <Offset>[
    _p(0, -262), _p(250, -245), _p(450, -150), _p(580, 30), _p(650, 250), _p(668, 520), _p(660, 800), _p(655, 1100),
    _p(668, 1300), _p(662, 1392),
  ];
  // Layered ends: uneven lengths.
  final bottomRight = <Offset>[_p(600, 1438), _p(560, 1384), _p(512, 1440), _p(470, 1392), _p(432, 1425)];
  final innerRight = <Offset>[
    _p(420, 1425), _p(412, 1200), _p(404, 1000), _p(412, 800), _p(440, 620), _p(470, 480), _p(458, 350), _p(392, 235),
    _p(262, 152), _p(112, 112), _p(0, 96),
  ];
  final mass = _symmetric(c, outerRight, innerRight, bottomRight: bottomRight);
  paintHairMass(
    canvas, mass, honey,
    flow: (p) {
      if (p.dy < c.originY + 200) return radialFrom(_cv(c, _p(0, -140)), downBias: 0.6)(p);
      return Offset(((p.dx - c.originX) > 0 ? 1 : -1) * 0.12 + 0.18 * math.sin(p.dy / 120), 1);
    },
    strands: 2200, strandLength: 220, strandWidth: 3.2, seed: 101,
    highlights: [
      highlight(toCanvas(c, [_p(-440, -60), _p(-250, -190), _p(40, -225), _p(300, -170)])),
      highlight(toCanvas(c, [_p(-575, 280), _p(-590, 700), _p(-575, 1100), _p(-540, 1350)])),
      highlight(toCanvas(c, [_p(575, 280), _p(590, 700), _p(575, 1100), _p(540, 1350)])),
    ],
    highlightAlpha: 0.42,
    feather: smoothPath(toCanvas(c, [_p(392, 235), _p(262, 152), _p(112, 112), _p(0, 96), _p(-112, 112), _p(-262, 152), _p(-392, 235)])),
  );
  // Layer lines.
  for (final side in [-1.0, 1.0]) {
    for (final y in [900.0, 1150.0]) {
      canvas.drawPath(
        smoothPath(toCanvas(c, [_p(side * 410, y), _p(side * 520, y + 22), _p(side * 650, y + 5)])),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 5
          ..color = honey.dark.withValues(alpha: 0.5),
      );
    }
  }
}
