// The 5 original beard overlays. Face units as in art_kit.dart; the beard canvas starts at face-box
// y = 884 (just under the nose base) and is 1100 wide. The mouth sits at y = 1014 (corners x = +-135);
// every style keeps an oval "pocket" around the lips clear so the mouth stays visible.
import 'dart:ui';

import 'art_kit.dart';

const _p = Offset.new;

/// Jaw outline of the template face, right half, top -> chin.
final _jaw = [_p(430, 884), _p(400, 950), _p(340, 1060), _p(280, 1170), _p(200, 1240), _p(110, 1285), _p(0, 1300)];

Path _pocket(ArtCanvas c, {double rx = 150, double ry = 50}) =>
    Path()..addOval(Rect.fromCenter(center: c.at(0, 1014), width: rx * 2, height: ry * 2));

/// The jaw (grown by [grow] units, chin pushed down by [chinExtra]) as a closed path, extended upward by
/// [lift] so a difference with a "cheek clear" path can cut the upper edge.
Path _jawShape(ArtCanvas c, {double grow = 0, double chinExtra = 0, double top = 700}) {
  final right = [
    _p(430 + grow + 30, top),
    for (var i = 0; i < _jaw.length; i++)
      _p(_jaw[i].dx + (i == _jaw.length - 1 ? 0 : grow), _jaw[i].dy + (i == 0 ? 0 : grow * 0.9 + chinExtra * i / (_jaw.length - 1))),
  ];
  final pts = [..._mirrorList(right), ...right.take(right.length - 1)];
  return smoothPath(toCanvas(c, pts), closed: true);
}

List<Offset> _mirrorList(List<Offset> r) => mirrored(r);

/// Region above the cheek line (to be removed from the jaw shape).
Path _cheekClear(ArtCanvas c, List<Offset> lineRight) {
  final pts = [..._mirrorList(lineRight), ...lineRight.skip(1)];
  final path = Path();
  addSmooth(path, toCanvas(c, pts), startWithMove: true);
  final first = c.at(pts.first.dx, 640);
  final last = c.at(pts.last.dx, 640);
  path
    ..lineTo(last.dx, last.dy)
    ..lineTo(first.dx, first.dy)
    ..close();
  return path;
}

Path _minus(Path a, Path b) => Path.combine(PathOperation.difference, a, b);

Offset Function(Offset) _beardFlow(ArtCanvas c) => (p) {
      final x = p.dx - c.originX;
      final y = p.dy - c.originY;
      if (y < 1080) return Offset(x.sign * 0.9, 0.45); // moustache / cheeks: outward and down
      return Offset(x * 0.0016, 1); // jaw: down, fanning out slightly
    };

// ------------------------------------------------------------------ 1 Light Stubble

void paintLightStubble(Canvas canvas, ArtCanvas c) {
  final clear = _cheekClear(c, [_p(430, 884), _p(350, 930), _p(260, 975), _p(180, 945), _p(90, 925), _p(0, 920)]);
  final region = _minus(_minus(_jawShape(c, grow: 4, chinExtra: 10), clear), _pocket(c, rx: 160, ry: 58));
  final bounds = region.getBounds();
  canvas.drawPath(
    region,
    Paint()
      ..shader = Gradient.linear(bounds.topCenter, bounds.bottomCenter, [
        const Color(0xFF2A1F19).withValues(alpha: 0.10),
        const Color(0xFF2A1F19).withValues(alpha: 0.30),
      ]),
  );
  stipple(
    canvas, region, const Color(0xFF1C1512),
    count: 8500, minRadius: 1.7, maxRadius: 3.3, seed: 201,
    density: (p) {
      final x = (p.dx - c.originX).abs();
      final y = p.dy - c.originY;
      final edge = ((y - 884) / 150).clamp(0.6, 1.0); // thinner near the cheek line
      final side = (1 - (x - 380).clamp(0, 120) / 240).clamp(0.4, 1.0);
      return edge * side;
    },
  );
}

// ------------------------------------------------------------------ 2 Short Boxed Beard

void paintShortBoxed(Canvas canvas, ArtCanvas c) {
  final clear = _cheekClear(c, [_p(470, 884), _p(410, 884), _p(335, 925), _p(255, 962), _p(185, 940), _p(95, 915), _p(0, 908)]);
  final pocket = _pocket(c, rx: 150, ry: 50);
  final mass = _minus(_minus(_jawShape(c, grow: 18, chinExtra: 48), clear), pocket);
  paintBeardMass(
    canvas, mass, chestnut,
    flow: _beardFlow(c), strands: 2600, strandLength: 70, seed: 211,
    feather: smoothPath(toCanvas(c, [_p(410, 884), _p(335, 925), _p(255, 962), _p(185, 940), _p(95, 915), _p(0, 908), _p(-95, 915), _p(-185, 940), _p(-255, 962), _p(-335, 925), _p(-410, 884)])),
  );
}

// ------------------------------------------------------------------ 3 Full Beard

void paintFullBeard(Canvas canvas, ArtCanvas c) {
  final clear = _cheekClear(c, [_p(480, 884), _p(430, 884), _p(360, 905), _p(280, 925), _p(190, 915), _p(95, 905), _p(0, 900)]);
  final pocket = _pocket(c, rx: 155, ry: 52);
  final mass = _minus(_minus(_jawShape(c, grow: 48, chinExtra: 140), clear), pocket);
  paintBeardMass(
    canvas, mass, saltPepper,
    flow: _beardFlow(c), strands: 4200, strandLength: 90, strandWidth: 3, seed: 221,
    feather: smoothPath(toCanvas(c, [_p(430, 884), _p(360, 905), _p(280, 925), _p(190, 915), _p(95, 905), _p(0, 900), _p(-95, 905), _p(-190, 915), _p(-280, 925), _p(-360, 905), _p(-430, 884)])),
  );
}

// ------------------------------------------------------------------ 4 Goatee

void paintGoatee(Canvas canvas, ArtCanvas c) {
  final ring = Path()..addOval(Rect.fromCenter(center: c.at(0, 1014), width: 390, height: 196));
  final chin = smoothPath(
    toCanvas(c, [_p(-175, 1060), _p(-190, 1150), _p(-150, 1262), _p(-70, 1350), _p(0, 1385), _p(70, 1350), _p(150, 1262), _p(190, 1150), _p(175, 1060), _p(0, 1040)]),
    closed: true,
  );
  final mass = _minus(Path.combine(PathOperation.union, ring, chin), _pocket(c, rx: 150, ry: 50));
  paintBeardMass(
    canvas, mass, blackHair,
    flow: _beardFlow(c), strands: 1700, strandLength: 70, seed: 231,
    feather: Path()..addOval(Rect.fromCenter(center: c.at(0, 1014), width: 300, height: 100)),
  );
}

// ------------------------------------------------------------------ 5 Mustache

void paintMustache(Canvas canvas, ArtCanvas c) {
  final upper = [_p(0, 908), _p(90, 898), _p(190, 914), _p(270, 958), _p(325, 1030), _p(335, 1090)];
  final lower = [_p(298, 1092), _p(252, 1034), _p(190, 990), _p(110, 968), _p(0, 972)];
  final right = [...upper, ...lower];
  final pts = [...right, ...mirrored(right).skip(1)];
  final mass = smoothPath(toCanvas(c, pts), closed: true);
  paintBeardMass(
    canvas, mass, darkBrown,
    flow: (p) => Offset((p.dx - c.originX).sign * 0.9, 0.5),
    strands: 1100, strandLength: 60, seed: 241, strandWidth: 3,
  );
}
