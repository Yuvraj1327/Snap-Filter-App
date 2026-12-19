// Drawing helpers for the original vector filter art (regenerate with tool/build_filter_assets.sh).
// Pure dart:ui: the same Skia renderer Flutter uses, so the PNGs are anti-aliased vector renders.
import 'dart:math' as math;
import 'dart:ui';

/// Art is drawn in "face units": the face box is 1000 wide and 1300 tall (the typical ML Kit box
/// proportions), x measured from the face centre, y from the TOP of the face box going down.
const double faceW = 1000;
const double faceH = 1300;

/// A hair or beard picture's own coordinate frame.
class ArtCanvas {
  ArtCanvas({required this.width, required this.height, required this.originX, required this.originY});

  final double width;
  final double height;

  /// Canvas pixel of face-unit (0, 0): the top centre of the face box.
  final double originX;
  final double originY;

  Offset at(double x, double y) => Offset(originX + x, originY + y);

  /// Hair template: [edge] is the picture's bottom edge as a fraction of the face height.
  factory ArtCanvas.hair({required double height, double edge = 0.32}) =>
      ArtCanvas(width: 1500, height: height, originX: 750, originY: height - edge * faceH);

  /// Beard template: the picture's top edge sits [gap] x face height under the nose base (0.65 of the box).
  factory ArtCanvas.beard({required double height, double gap = 0.03}) =>
      ArtCanvas(width: 1100, height: height, originX: 550, originY: -(noseY + gap * faceH));

  static const double noseY = 0.65 * faceH;
}

class Palette {
  const Palette(this.dark, this.mid, this.light, this.shine);

  final Color dark;
  final Color mid;
  final Color light;
  final Color shine;
}

const blackHair = Palette(Color(0xFF0E0C0B), Color(0xFF23201E), Color(0xFF4A4541), Color(0xFFB5B0AA));
const darkBrown = Palette(Color(0xFF1F150F), Color(0xFF3B2A1E), Color(0xFF6B4D36), Color(0xFFC9A98A));
const chestnut = Palette(Color(0xFF2B180D), Color(0xFF5A3620), Color(0xFF8E5C37), Color(0xFFE0B98F));
const auburn = Palette(Color(0xFF2E120A), Color(0xFF6B2F18), Color(0xFFA5522A), Color(0xFFF0B084));
const honey = Palette(Color(0xFF3A2814), Color(0xFF7A5A33), Color(0xFFB88C55), Color(0xFFF2DDB2));
const saltPepper = Palette(Color(0xFF1A1816), Color(0xFF3B3835), Color(0xFF7D7873), Color(0xFFD9D5CF));

// ---------------------------------------------------------------- geometry

/// Catmull-Rom spline through [pts] as cubic Béziers. Appends to [path] (lineTo the first point if
/// the path already has a current point).
void addSmooth(Path path, List<Offset> pts, {bool startWithMove = false, double tension = 1}) {
  if (pts.isEmpty) return;
  if (startWithMove) {
    path.moveTo(pts.first.dx, pts.first.dy);
  } else {
    path.lineTo(pts.first.dx, pts.first.dy);
  }
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = pts[math.max(i - 1, 0)];
    final p1 = pts[i];
    final p2 = pts[i + 1];
    final p3 = pts[math.min(i + 2, pts.length - 1)];
    final c1 = p1 + (p2 - p0) * (tension / 6);
    final c2 = p2 - (p3 - p1) * (tension / 6);
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
}

Path smoothPath(List<Offset> pts, {bool closed = false}) {
  final path = Path();
  if (!closed) {
    addSmooth(path, pts, startWithMove: true);
    return path;
  }
  // Closed spline: wrap two points each way so the join is smooth.
  final n = pts.length;
  path.moveTo(pts[0].dx, pts[0].dy);
  for (var i = 0; i < n; i++) {
    final p0 = pts[(i - 1 + n) % n];
    final p1 = pts[i];
    final p2 = pts[(i + 1) % n];
    final p3 = pts[(i + 2) % n];
    final c1 = p1 + (p2 - p0) / 6;
    final c2 = p2 - (p3 - p1) / 6;
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  path.close();
  return path;
}

Path polyPath(List<Offset> pts, {bool close = true}) {
  final path = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (final p in pts.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  if (close) path.close();
  return path;
}

/// Mirrors a list of face-unit points about the centre line, reversing the order.
List<Offset> mirrored(List<Offset> pts) => [for (final p in pts.reversed) Offset(-p.dx, p.dy)];

List<Offset> toCanvas(ArtCanvas c, List<Offset> pts) => [for (final p in pts) c.at(p.dx, p.dy)];

/// A hair silhouette: [outer] runs bottom-left -> over the top -> bottom-right, [inner] runs from the
/// bottom-right back across the front hairline to the bottom-left. [bottomRight] / [bottomLeft] are
/// straight polyline pieces joining the two at the bottom (a zig-zag for layered tips); empty = a straight cut.
Path ringPath(
  List<Offset> outer,
  List<Offset> inner, {
  List<Offset> bottomRight = const [],
  List<Offset> bottomLeft = const [],
}) {
  final path = Path();
  addSmooth(path, outer, startWithMove: true);
  for (final p in bottomRight) {
    path.lineTo(p.dx, p.dy);
  }
  addSmooth(path, inner);
  for (final p in bottomLeft) {
    path.lineTo(p.dx, p.dy);
  }
  path.close();
  return path;
}

// ---------------------------------------------------------------- painting

/// Seeded so every build produces the identical image.
math.Random seeded(int seed) => math.Random(seed);

/// Fills [mass] like a mass of hair: gradient, many fine strands following [flow], edge shading,
/// optional glossy [highlights] and a soft [feather] along the front hairline so it blends into skin.
void paintHairMass(
  Canvas canvas,
  Path mass,
  Palette p, {
  required Offset Function(Offset) flow,
  int strands = 700,
  double strandLength = 130,
  double strandWidth = 3,
  int seed = 1,
  List<Path> highlights = const [],
  double highlightAlpha = 0.5,
  Path? feather,
  double featherSigma = 9,
  double featherWidth = 26,
}) {
  final bounds = mass.getBounds();
  final rng = seeded(seed);
  canvas.saveLayer(bounds.inflate(60), Paint());

  canvas.drawPath(
    mass,
    Paint()
      ..isAntiAlias = true
      ..shader = Gradient.linear(bounds.topCenter, bounds.bottomCenter, [p.mid, p.dark]),
  );

  canvas.save();
  canvas.clipPath(mass);

  // Fine strands.
  for (var i = 0; i < strands; i++) {
    var pos = Offset(bounds.left + rng.nextDouble() * bounds.width, bounds.top + rng.nextDouble() * bounds.height);
    var tries = 0;
    while (!mass.contains(pos) && tries++ < 20) {
      pos = Offset(bounds.left + rng.nextDouble() * bounds.width, bounds.top + rng.nextDouble() * bounds.height);
    }
    if (!mass.contains(pos)) continue;
    final path = Path()..moveTo(pos.dx, pos.dy);
    final steps = 6 + rng.nextInt(6);
    final step = strandLength / steps * (0.7 + rng.nextDouble() * 0.6);
    var cur = pos;
    for (var s = 0; s < steps; s++) {
      var d = flow(cur);
      d = Offset(d.dx + (rng.nextDouble() - 0.5) * 0.25, d.dy + (rng.nextDouble() - 0.5) * 0.25);
      final len = d.distance == 0 ? 1.0 : d.distance;
      cur = cur + d / len * step;
      path.lineTo(cur.dx, cur.dy);
    }
    final light = rng.nextDouble() < 0.55;
    final color = Color.lerp(p.dark, light ? p.light : p.mid, rng.nextDouble())!
        .withValues(alpha: 0.28 + rng.nextDouble() * 0.3);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = strandWidth * (0.6 + rng.nextDouble() * 0.9)
        ..color = color,
    );
  }

  // Edge shading: darker toward the outline, so the mass has volume.
  canvas.drawPath(
    mass,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 70
      ..color = p.dark.withValues(alpha: 0.7)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
  );

  // Soft glossy bands.
  for (final h in highlights) {
    canvas.drawPath(
      h,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 34
        ..color = p.shine.withValues(alpha: highlightAlpha * 0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawPath(
      h,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 7
        ..color = p.shine.withValues(alpha: highlightAlpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
  }
  canvas.restore();

  // Outline.
  canvas.drawPath(
    mass,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = p.dark.withValues(alpha: 0.9),
  );

  // Fade the hairline into the skin.
  if (feather != null) {
    canvas.drawPath(
      feather,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = featherWidth
        ..strokeCap = StrokeCap.round
        ..blendMode = BlendMode.dstOut
        ..color = const Color(0xCC000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, featherSigma),
    );
  }
  canvas.restore();
}

/// A flow field that grows outward from [crown].
Offset Function(Offset) radialFrom(Offset crown, {double downBias = 0.2}) => (p) {
      final d = p - crown;
      final len = d.distance == 0 ? 1.0 : d.distance;
      return Offset(d.dx / len, d.dy / len + downBias);
    };

/// Strands that run straight with a slight lean ([lean] radians from vertical, positive = to the right).
Offset Function(Offset) straight({double dx = 0, double dy = 1}) => (p) => Offset(dx, dy);

/// A glossy highlight curve through [pts].
Path highlight(List<Offset> pts) => smoothPath(pts);

/// Random dots (stubble, faded sides) inside [region], skipping [exclude], with density from [density].
void stipple(
  Canvas canvas,
  Path region,
  Color color, {
  required int count,
  required double Function(Offset) density,
  Path? exclude,
  double minRadius = 1.6,
  double maxRadius = 3.2,
  int seed = 7,
}) {
  final rng = seeded(seed);
  final bounds = region.getBounds();
  var placed = 0;
  var attempts = 0;
  while (placed < count && attempts < count * 40) {
    attempts++;
    final p = Offset(bounds.left + rng.nextDouble() * bounds.width, bounds.top + rng.nextDouble() * bounds.height);
    if (!region.contains(p)) continue;
    if (exclude != null && exclude.contains(p)) continue;
    if (rng.nextDouble() > density(p)) continue;
    placed++;
    canvas.drawCircle(
      p,
      minRadius + rng.nextDouble() * (maxRadius - minRadius),
      Paint()..color = color.withValues(alpha: 0.28 + rng.nextDouble() * 0.5),
    );
  }
}

/// Dense beard fur: short strands along [flow] clipped to [mass].
void paintBeardMass(
  Canvas canvas,
  Path mass,
  Palette p, {
  required Offset Function(Offset) flow,
  int strands = 1800,
  double strandLength = 70,
  double strandWidth = 2.6,
  int seed = 3,
  double baseAlpha = 0.93,
  Path? feather,
  double featherSigma = 7,
}) {
  final bounds = mass.getBounds();
  final rng = seeded(seed);
  canvas.saveLayer(bounds.inflate(40), Paint());
  canvas.drawPath(
    mass,
    Paint()
      ..shader = Gradient.linear(bounds.topCenter, bounds.bottomCenter, [
        p.mid.withValues(alpha: baseAlpha),
        p.dark.withValues(alpha: baseAlpha),
      ]),
  );
  canvas.save();
  canvas.clipPath(mass);
  for (var i = 0; i < strands; i++) {
    var pos = Offset(bounds.left + rng.nextDouble() * bounds.width, bounds.top + rng.nextDouble() * bounds.height);
    var tries = 0;
    while (!mass.contains(pos) && tries++ < 20) {
      pos = Offset(bounds.left + rng.nextDouble() * bounds.width, bounds.top + rng.nextDouble() * bounds.height);
    }
    if (!mass.contains(pos)) continue;
    final path = Path()..moveTo(pos.dx, pos.dy);
    var cur = pos;
    final steps = 4 + rng.nextInt(4);
    final step = strandLength / steps * (0.6 + rng.nextDouble() * 0.8);
    for (var s = 0; s < steps; s++) {
      var d = flow(cur);
      d = Offset(d.dx + (rng.nextDouble() - 0.5) * 0.5, d.dy + (rng.nextDouble() - 0.5) * 0.5);
      final len = d.distance == 0 ? 1.0 : d.distance;
      cur = cur + d / len * step;
      path.lineTo(cur.dx, cur.dy);
    }
    final color = Color.lerp(p.dark, rng.nextBool() ? p.light : p.mid, rng.nextDouble())!
        .withValues(alpha: 0.3 + rng.nextDouble() * 0.4);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = strandWidth * (0.6 + rng.nextDouble())
        ..color = color,
    );
  }
  canvas.drawPath(
    mass,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 46
      ..color = p.dark.withValues(alpha: 0.55)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
  );
  canvas.restore();
  if (feather != null) {
    canvas.drawPath(
      feather,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 22
        ..strokeCap = StrokeCap.round
        ..blendMode = BlendMode.dstOut
        ..color = const Color(0xB0000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, featherSigma),
    );
  }
  canvas.restore();
}
