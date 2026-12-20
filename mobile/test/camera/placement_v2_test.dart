import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/camera/ar/one_euro_filter.dart';
import 'package:snap_filter_app/features/camera/ar/placement_v2.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';
import 'package:snap_filter_app/features/camera/domain/filter_placement.dart';
import 'package:snap_filter_app/models/filter_models.dart';

/// The template face the bundled art (and the backend preview) is drawn on: box 1000 x 1300.
TrackedFace templateFace({
  double yawDeg = 0,
  double noseShift = 0,
  double? pitchDeg,
  List<Offset> oval = const [],
  double eyeSlope = 0,
  Offset origin = Offset.zero,
  double scale = 1,
}) {
  Offset p(double x, double y) => origin + Offset(x, y) * scale;
  return TrackedFace(
    boundingBox: Rect.fromLTWH(origin.dx - 500 * scale, origin.dy, 1000 * scale, 1300 * scale),
    points: {
      FacePoint.leftEye: p(175, 520 + eyeSlope),
      FacePoint.rightEye: p(-175, 520 - eyeSlope),
      FacePoint.noseBase: p(noseShift, 845),
      FacePoint.leftMouth: p(135, 1014),
      FacePoint.rightMouth: p(-135, 1014),
      FacePoint.bottomMouth: p(0, 1050),
    },
    headYaw: yawDeg == 0 ? null : yawDeg,
    headPitch: pitchDeg,
    faceOval: oval,
  );
}

FilterPlacement hair() => FilterPlacement.tryParse({
      'v': 2, 'kind': 'hair', 'aspect': 0.6, 'anchor': [0.5, 0.5], 'ref_w': 0.85, 'ref': 'opening', 'target': 0.875,
    })!;

FilterPlacement beard({bool profile = true}) => FilterPlacement.tryParse({
      'v': 2, 'kind': 'beard', 'aspect': 0.6, 'anchor': [0.5, 0.0], 'ref_w': 0.9, 'ref': 'cheek', 'target': 0.9, 'style': 'full',
      if (profile) 'profile': List.generate(8, (_) => [0.05, 0.95]),
    })!;

List<Offset> ellipse(double cx, double cy, double rx, double ry, {int n = 36}) =>
    [for (var i = 0; i < n; i++) Offset(cx + rx * math.cos(2 * math.pi * i / n), cy + ry * math.sin(2 * math.pi * i / n))];

void main() {
  group('FilterPlacement.tryParse', () {
    Map<String, dynamic> valid() => {
          'v': 2, 'kind': 'hair', 'aspect': 0.6, 'anchor': [0.5, 0.5], 'ref_w': 0.8, 'target': 0.9, 'ref': 'mass',
        };

    test('reads a valid v2 placement', () {
      final p = FilterPlacement.tryParse(valid())!;
      expect(p.kind, PlacementKind.hair);
      expect(p.anchor, const Offset(0.5, 0.5));
      expect(p.refW, 0.8);
    });

    test('anything unusable becomes null so the built-in layout is kept', () {
      expect(FilterPlacement.tryParse(null), isNull);
      expect(FilterPlacement.tryParse('x'), isNull);
      for (final change in <String, Object?>{
        'v': 1, 'kind': 'hat', 'aspect': 0, 'ref_w': 0, 'target': 9, 'anchor': [2, 0], 'anchor ': [0.5], 'aspect_': null,
      }.entries) {
        final json = valid();
        if (change.key == 'anchor ') {
          json['anchor'] = change.value;
        } else if (change.key == 'aspect_') {
          json.remove('aspect');
        } else {
          json[change.key] = change.value;
        }
        expect(FilterPlacement.tryParse(json), isNull, reason: '${change.key} = ${change.value}');
      }
      expect(FilterPlacement.tryParse({...valid()}..remove('target')), isNull);
    });

    test('a beard profile keeps usable rows and nulls the rest', () {
      final p = FilterPlacement.tryParse({
        ...valid(), 'kind': 'beard',
        'profile': [[0.1, 0.9], null, [0.5, 0.4], 'x'],
      })!;
      expect(p.profile.length, 4);
      expect(p.profile[0]!.x0, 0.1);
      expect(p.profile.skip(1), everyElement(isNull));
    });

    test('FilterSummary carries it, and a broken record just has none', () {
      final base = {
        'id': 'a', 'name': 'n', 'category_id': 'c', 'category_name': 'Hairstyles', 'sort_order': 0,
        'updated_at': '2026-12-20T10:00:00Z',
      };
      expect(FilterSummary.fromJson({...base, 'placement': valid()}).placement, isNotNull);
      expect(FilterSummary.fromJson({...base, 'placement': {'v': 9}}).placement, isNull);
      expect(FilterSummary.fromJson(base).placement, isNull);
    });
  });

  group('parity with the backend preview (15 real filters)', () {
    final fixture = jsonDecode(File('test/fixtures/filter_placements.json').readAsStringSync()) as Map<String, dynamic>;

    test('the fixture is there and covers all 15', () => expect(fixture.length, 15));

    for (final entry in fixture.entries) {
      test('${entry.key}: same rectangle on the template face as the backend', () {
        final placement = FilterPlacement.tryParse(entry.value['placement'])!;
        final params = placeFromMetadata(templateFace(), placement);
        final b = buildOverlayMesh(params, placement).bounds;
        final r = (entry.value['template_rect'] as List).map((v) => (v as num).toDouble()).toList();
        expect(b.left, closeTo(r[0], 0.6));
        expect(b.top, closeTo(r[1], 0.6));
        expect(b.width, closeTo(r[2], 0.6));
        expect(b.height, closeTo(r[3], 0.6));
      });
    }
  });

  group('parity with the backend validation (shared cases)', () {
    final cases = jsonDecode(File('test/fixtures/placement_validation_cases.json').readAsStringSync()) as List<dynamic>;

    test('there are cases', () => expect(cases.length, greaterThanOrEqualTo(15)));

    for (final c in cases) {
      test('${c['name']}: ${c['valid'] ? 'accepted' : 'rejected, so the built-in layout is used'}', () {
        expect(FilterPlacement.tryParse(c['placement']) != null, c['valid'] as bool);
      });
    }
  });

  group('placeFromMetadata', () {
    test('is independent of where the face is and how big it is', () {
      final a = buildOverlayMesh(placeFromMetadata(templateFace(), hair()), hair()).bounds;
      final moved = templateFace(origin: const Offset(300, 200), scale: 0.5);
      final b = buildOverlayMesh(placeFromMetadata(moved, hair()), hair()).bounds;
      expect(b.width, closeTo(a.width * 0.5, 1e-6));
      expect(b.height, closeTo(a.height * 0.5, 1e-6));
      expect(b.left, closeTo(300 + a.left * 0.5, 1e-6));
      expect(b.top, closeTo(200 + a.top * 0.5, 1e-6));
    });

    test('hair pins its anchor to the forehead, a beard pins its top under the nose', () {
      final h = placeFromMetadata(templateFace(), hair());
      expect(h.anchor.dx, closeTo(0, 1e-9));
      expect(h.anchor.dy, closeTo(hairlineBelowBoxTop * 1300, 1e-9));
      final b = placeFromMetadata(templateFace(), beard());
      expect(b.anchor.dy, closeTo(845 + beardTopBelowNose * 1300, 1e-9));
    });

    test('roll follows the eye line and tilts the placement about the face centre', () {
      final level = placeFromMetadata(templateFace(), hair());
      final tilted = placeFromMetadata(templateFace(eyeSlope: 50), hair());
      expect(tilted.angle, isNot(0));
      expect(tilted.angle.abs(), closeTo(math.atan2(100, 350), 1e-9));
      final pivot = const Offset(0, 650);
      expect((tilted.anchor - pivot).distance, closeTo((level.anchor - pivot).distance, 1e-6));
    });

    test('a turned head: the sign comes from the nose, the size from the tracker', () {
      final right = templateFace(yawDeg: 30, noseShift: 70);
      final left = templateFace(yawDeg: 30, noseShift: -70); // tracker angle sign is irrelevant
      expect(signedYaw(right), closeTo(30 * math.pi / 180, 1e-9));
      expect(signedYaw(left), closeTo(-30 * math.pi / 180, 1e-9));
      expect(signedYaw(templateFace(yawDeg: 30)), 0, reason: 'nose centred: no side to pick');
      expect(signedYaw(templateFace()), 0);
    });

    test('without a tracker angle the turn is estimated from the nose position', () {
      expect(signedYaw(templateFace(noseShift: 100)), greaterThan(0.3));
      expect(signedYaw(templateFace(noseShift: -100)), lessThan(-0.3));
    });

    test('the face width is corrected for the box narrowing when the head turns', () {
      final front = placeFromMetadata(templateFace(), hair());
      final turned = placeFromMetadata(templateFace(yawDeg: 40, noseShift: 90), hair());
      expect(turned.faceWidth, greaterThan(front.faceWidth));
      expect(turned.faceWidth / front.faceWidth, lessThan(1 / 0.62 + 1e-9));
    });

    test('face visibility counts the share of the box inside the image', () {
      const size = Size(400, 300);
      TrackedFace at(Rect r) => TrackedFace(boundingBox: r);
      expect(visibleFraction(at(const Rect.fromLTWH(100, 50, 100, 100)), size), 1);
      expect(visibleFraction(at(const Rect.fromLTWH(-50, 50, 100, 100)), size), closeTo(0.5, 1e-9));
      expect(visibleFraction(at(const Rect.fromLTWH(500, 50, 100, 100)), size), 0);
      expect(visibleFraction(at(Rect.zero), size), 0);
    });
  });

  group('head turn (mesh warp)', () {
    Rect boundsFor(TrackedFace f, FilterPlacement p) => buildOverlayMesh(placeFromMetadata(f, p), p).bounds;

    test('a turn to the right moves the picture left of the anchor and squeezes the far side, mirrored for left', () {
      final p = hair();
      final front = boundsFor(templateFace(), p);
      final right = boundsFor(templateFace(yawDeg: 30, noseShift: 80), p);
      final left = boundsFor(templateFace(yawDeg: 30, noseShift: -80), p);
      expect(right.center.dx, lessThan(front.center.dx - 10));
      expect(left.center.dx, greaterThan(front.center.dx + 10));
      expect((right.center.dx - front.center.dx).abs(), closeTo((left.center.dx - front.center.dx).abs(), 8));
      // Foreshortened overall compared with the same width drawn flat.
      final flat = placeFromMetadata(templateFace(yawDeg: 30, noseShift: 80), p).width;
      expect(right.width, lessThan(flat));
    });

    test('no turn and no nod leaves a flat, undistorted grid', () {
      final p = hair();
      final mesh = buildOverlayMesh(placeFromMetadata(templateFace(), p), p);
      expect(mesh.positions.length, (mesh.cols + 1) * (mesh.rows + 1));
      expect(mesh.indices.length, mesh.cols * mesh.rows * 6);
      // Columns are evenly spaced when frontal.
      final row = mesh.positions.take(mesh.cols + 1).toList();
      final step = row[1].dx - row[0].dx;
      for (var i = 1; i < row.length; i++) {
        expect(row[i].dx - row[i - 1].dx, closeTo(step, 1e-6));
        expect(row[i].dy, closeTo(row[0].dy, 1e-6));
      }
      expect(mesh.uv.first, Offset.zero);
      expect(mesh.uv.last, const Offset(1, 1));
    });

    test('a nod shortens the picture; it never grows or flips', () {
      final p = hair();
      final up = boundsFor(templateFace(pitchDeg: 30), p);
      final front = boundsFor(templateFace(), p);
      expect(up.height, lessThan(front.height));
      expect(up.height, greaterThan(front.height * 0.8));
      expect(boundsFor(templateFace(pitchDeg: 200), p).height, greaterThan(front.height * 0.7), reason: 'clamped');
    });

    test('extreme tracker angles stay bounded', () {
      final p = hair();
      final b = boundsFor(templateFace(yawDeg: 89, noseShift: 200), p);
      expect(b.width.isFinite && b.height.isFinite, isTrue);
      expect(b.width, lessThan(placeFromMetadata(templateFace(), p).width * 2));
    });
  });

  group('beard jaw fitting', () {
    test('rows are nudged towards the tracked jaw, only partly and within limits', () {
      final p = beard();
      final narrow = placeFromMetadata(templateFace(oval: ellipse(0, 900, 300, 800)), p).rowScale;
      final wide = placeFromMetadata(templateFace(oval: ellipse(0, 900, 900, 800)), p).rowScale;
      expect(narrow.length, 8);
      const lo = 1 + (0.92 - 1) * jawFitStrength;
      const hi = 1 + (1.08 - 1) * jawFitStrength;
      expect(narrow, everyElement(closeTo(lo, 1e-9)));
      expect(wide, everyElement(closeTo(hi, 1e-9)));
      final mid = placeFromMetadata(templateFace(oval: ellipse(0, 900, 470, 800)), p).rowScale;
      expect(mid, everyElement(inInclusiveRange(lo, hi)));
    });

    test('and not at all without an outline, without a profile, for hair, or for a strongly rolled head', () {
      final oval = ellipse(0, 900, 300, 800);
      expect(placeFromMetadata(templateFace(), beard()).rowScale, isEmpty);
      expect(placeFromMetadata(templateFace(oval: oval), beard(profile: false)).rowScale, isEmpty);
      expect(placeFromMetadata(templateFace(oval: oval), hair()).rowScale, isEmpty);
      expect(placeFromMetadata(templateFace(oval: oval, eyeSlope: 150), beard()).rowScale, isEmpty);
    });

    test('ovalWidthAt measures a polygon and misses outside it', () {
      final o = ellipse(0, 0, 100, 50, n: 72);
      expect(ovalWidthAt(o, 0)!, closeTo(200, 1));
      expect(ovalWidthAt(o, 49)!, lessThan(60));
      expect(ovalWidthAt(o, 80), isNull);
    });

    test('row scales change the shape of the mesh', () {
      final p = beard();
      final base = placeFromMetadata(templateFace(), p);
      final wider = PlacementParams(
        anchor: base.anchor, width: base.width, angle: base.angle, faceWidth: base.faceWidth,
        rowScale: List.filled(8, 1.1),
      );
      expect(buildOverlayMesh(wider, p).bounds.width, closeTo(buildOverlayMesh(base, p).bounds.width * 1.1, 1e-6));
    });
  });

  group('smoothing', () {
    test('One Euro: a still signal loses its jitter, a jump is followed quickly', () {
      // Values are in "image heights" (about 0..1), the unit PlacementSmoother feeds it.
      final f = OneEuroFilter(minCutoff: 1.0, beta: 2);
      final rng = math.Random(7);
      final raw = <double>[], out = <double>[];
      for (var i = 0; i < 60; i++) {
        final noisy = 1 + (rng.nextDouble() - 0.5) * 0.04;
        raw.add(noisy);
        out.add(f.filter(noisy, i / 12));
      }
      double sd(List<double> v) {
        final m = v.reduce((a, b) => a + b) / v.length;
        return math.sqrt(v.map((x) => (x - m) * (x - m)).reduce((a, b) => a + b) / v.length);
      }
      expect(sd(out.skip(10).toList()), lessThan(sd(raw.skip(10).toList()) * 0.6));
      var last = 0.0;
      for (var i = 0; i < 6; i++) {
        last = f.filter(2, 5 + i / 12);
      }
      expect(last, greaterThan(1.8), reason: 'half a second after a jump it has nearly arrived');
      f.reset();
      expect(f.filter(5, 9), 5);
    });

    test('PlacementSmoother steadies a still face and keeps the roll angle continuous', () {
      final s = PlacementSmoother();
      final rng = math.Random(3);
      final jitter = <double>[], smooth = <double>[];
      for (var i = 0; i < 48; i++) {
        final dx = (rng.nextDouble() - 0.5) * 6;
        final raw = PlacementParams(anchor: Offset(200 + dx, 150), width: 300, angle: 0.1, faceWidth: 200);
        final out = s.smooth(raw, i / 12, 300);
        if (i > 8) {
          jitter.add(dx.abs());
          smooth.add((out.anchor.dx - 200).abs());
        }
      }
      double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
      expect(mean(smooth), lessThan(mean(jitter) * 0.6));
      // Roll crossing the +-pi wrap must not spin the picture round.
      final w = PlacementSmoother();
      w.smooth(const PlacementParams(anchor: Offset.zero, width: 1, angle: 3.1), 0, 1);
      final next = w.smooth(const PlacementParams(anchor: Offset.zero, width: 1, angle: -3.1), 0.1, 1);
      expect(next.angle, greaterThan(3.0));
    });

    test('PlacementParams interpolate and compare by value', () {
      const a = PlacementParams(anchor: Offset(0, 0), width: 100, angle: 0, rowScale: [1, 1, 1, 1, 1, 1, 1, 1]);
      const b = PlacementParams(anchor: Offset(10, 20), width: 200, angle: 1, rowScale: [2, 2, 2, 2, 2, 2, 2, 2]);
      final mid = PlacementParams.lerp(a, b, 0.5);
      expect(mid.anchor, const Offset(5, 10));
      expect(mid.width, 150);
      expect(mid.rowScale.first, 1.5);
      expect(a, const PlacementParams(anchor: Offset(0, 0), width: 100, angle: 0, rowScale: [1, 1, 1, 1, 1, 1, 1, 1]));
      expect(a == b, isFalse);
    });
  });
}
