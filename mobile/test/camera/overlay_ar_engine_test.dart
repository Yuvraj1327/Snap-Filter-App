import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snap_filter_app/features/camera/ar/overlay_ar_engine.dart';
import 'package:snap_filter_app/features/camera/ar/overlay_placement.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';

TrackedFace face({
  Rect box = const Rect.fromLTWH(100, 100, 200, 260),
  Map<FacePoint, Offset> points = const {},
  double? roll,
}) =>
    TrackedFace(boundingBox: box, points: points, headRoll: roll);

void main() {
  group('overlayAnchorFor', () {
    test('follows the words in the category and filter name', () {
      expect(overlayAnchorFor(categoryName: 'Beard Styles', name: 'Full'), OverlayAnchor.beard);
      expect(overlayAnchorFor(categoryName: 'Looks', name: 'Goatee 2'), OverlayAnchor.beard);
      expect(overlayAnchorFor(categoryName: 'Sunglasses', name: 'Aviator'), OverlayAnchor.glasses);
      expect(overlayAnchorFor(categoryName: 'Hair', name: 'Quiff'), OverlayAnchor.hair);
      expect(overlayAnchorFor(categoryName: 'test', name: 'test'), OverlayAnchor.hair);
      expect(overlayAnchorFor(), OverlayAnchor.hair);
    });
  });

  group('placeOverlay', () {
    test('hair: wider than the face, its bottom edge on the forehead, centred on the face', () {
      final p = placeOverlay(face(), OverlayAnchor.hair, 0.5);
      expect(p.width, closeTo(300, 1e-6));
      expect(p.height, closeTo(150, 1e-6));
      expect(p.center.dx, closeTo(200, 1e-6));
      // bottom = top + 32% of the face height = 100 + 83.2
      expect(p.center.dy + p.height / 2, closeTo(183.2, 1e-6));
      expect(p.angle, 0);
    });

    test('beard: starts just under the nose and is centred on the mouth', () {
      final p = placeOverlay(
        face(points: {
          FacePoint.noseBase: const Offset(200, 250),
          FacePoint.leftMouth: const Offset(170, 290),
          FacePoint.rightMouth: const Offset(240, 290),
        }),
        OverlayAnchor.beard,
        1,
      );
      expect(p.width, closeTo(220, 1e-6));
      expect(p.center.dx, closeTo(205, 1e-6));
      expect(p.center.dy - p.height / 2, closeTo(250 + 260 * 0.03, 1e-6));
    });

    test('glasses: sized by the distance between the eyes, centred between them', () {
      final p = placeOverlay(
        face(points: {FacePoint.leftEye: const Offset(240, 200), FacePoint.rightEye: const Offset(160, 200)}),
        OverlayAnchor.glasses,
        0.4,
      );
      expect(p.width, closeTo(80 * 2.2, 1e-6));
      expect(p.center, const Offset(200, 200));
    });

    test('falls back to the face box when landmarks are missing', () {
      expect(placeOverlay(face(), OverlayAnchor.glasses, 0.4).center.dy, closeTo(100 + 260 * 0.38, 1e-6));
      expect(placeOverlay(face(), OverlayAnchor.beard, 1).center.dy, greaterThan(250));
    });

    test('the tilt comes from the eye line and turns the placement about the face centre', () {
      // The eyes slope down to the right by 10 px over 100 px.
      final tilted = face(points: {FacePoint.leftEye: const Offset(150, 200), FacePoint.rightEye: const Offset(250, 210)});
      final angle = math.atan2(10, 100);
      expect(faceAngle(tilted), closeTo(angle, 1e-9));
      // Which eye is "left" does not matter.
      final swapped = face(points: {FacePoint.leftEye: const Offset(250, 210), FacePoint.rightEye: const Offset(150, 200)});
      expect(faceAngle(swapped), closeTo(angle, 1e-9));

      final level = placeOverlay(face(), OverlayAnchor.hair, 0.5);
      final turned = placeOverlay(tilted, OverlayAnchor.hair, 0.5);
      expect(turned.angle, closeTo(angle, 1e-9));
      // Rotating about the face centre keeps the distance to it.
      final pivot = const Offset(200, 230);
      expect((turned.center - pivot).distance, closeTo((level.center - pivot).distance, 1e-6));
    });

    test('without eyes the tracker roll is used, counter-clockwise being negative', () {
      expect(faceAngle(face(roll: 10)), closeTo(-10 * math.pi / 180, 1e-9));
      expect(faceAngle(face()), 0);
    });
  });

  test('primaryFace is the biggest face', () {
    final small = face(box: const Rect.fromLTWH(0, 0, 50, 50));
    final big = face(box: const Rect.fromLTWH(0, 0, 90, 90));
    expect(primaryFace(FaceFrame(faces: [small, big], imageSize: const Size(100, 100), mirrored: false)), big);
    expect(primaryFace(FaceFrame.empty), isNull);
  });

  group('OverlayArEngine', () {
    late Directory dir;
    late String overlayPath;
    late String stillPath;

    // A 100x50 solid red picture (what a filter's transparent PNG would be) and a 400x300 green photo.
    setUp(() {
      dir = Directory.systemTemp.createTempSync('overlay_engine_test');
      overlayPath = '${dir.path}/filter.png';
      File(overlayPath).writeAsBytesSync(
        img.encodePng(img.Image(width: 100, height: 50)..clear(img.ColorRgba8(255, 0, 0, 255))),
      );
      stillPath = '${dir.path}/still.jpg';
      File(stillPath).writeAsBytesSync(
        img.encodeJpg(img.Image(width: 400, height: 300)..clear(img.ColorRgba8(0, 200, 0, 255)), quality: 100),
      );
    });

    tearDown(() => dir.deleteSync(recursive: true));

    OverlayArEngine engine({void Function(bool mirror)? onNormalize}) => OverlayArEngine(
          normalize: (path, {required mirror}) async {
            onNormalize?.call(mirror);
            return path;
          },
        );

    const filter = ArFilter(id: 'f1', name: 'test', categoryName: 'test');
    const frame = FaceFrame(
      faces: [TrackedFace(boundingBox: Rect.fromLTWH(100, 100, 200, 260))],
      imageSize: Size(400, 300),
      mirrored: false,
    );

    img.Pixel pixelAt(String path, int x, int y) => img.decodeJpg(File(path).readAsBytesSync())!.getPixel(x, y);

    test('declares what it can really do', () {
      final caps = engine().capabilities;
      expect(caps.rendersFilters, isTrue);
      expect(caps.compositesCapture, isTrue);
      expect(caps.faceMesh3d, isFalse);
      expect(caps.multiFace, isFalse);
    });

    testWidgets('a photo that is not a picture is refused and the previous filter stays', (tester) async {
      await tester.runAsync(() async {
        final e = engine();
        await e.applyFilter(filter, assetPath: overlayPath);
        final bad = '${dir.path}/filter.zip';
        File(bad).writeAsBytesSync([1, 2, 3, 4]);
        await expectLater(e.applyFilter(filter, assetPath: bad), throwsA(isA<FormatException>()));
        e.onFaces(frame);
        // Still composes with the earlier picture.
        final out = await e.composeCapture(stillPath);
        expect(out, isNot(stillPath));
        await e.dispose();
      });
    });

    testWidgets('composes the picture onto the photo where the preview showed it', (tester) async {
      await tester.runAsync(() async {
        final e = engine();
        await e.applyFilter(filter, assetPath: overlayPath);
        e.onFaces(frame);
        final out = await e.composeCapture(stillPath);

        final decoded = img.decodeJpg(File(out).readAsBytesSync())!;
        expect((decoded.width, decoded.height), (400, 300));
        // Hair placement for this face: centre (200, 183.2 - 75) = (200, 108.2), 300 x 150.
        final inside = pixelAt(out, 200, 108);
        expect(inside.r, greaterThan(200));
        expect(inside.g, lessThan(60));
        // Far from the picture the photo is untouched.
        final outside = pixelAt(out, 10, 290);
        expect(outside.g, greaterThan(150));
        expect(outside.r, lessThan(60));
        await e.dispose();
      });
    });

    testWidgets('a front-camera photo is mirrored first and the picture is placed mirrored', (tester) async {
      await tester.runAsync(() async {
        bool? mirrorAsked;
        final e = engine(onNormalize: (m) => mirrorAsked = m);
        await e.applyFilter(filter, assetPath: overlayPath);
        // A small face at the left of the frame (x 20-60); a narrow picture hugs it.
        e.onFaces(const FaceFrame(
          faces: [TrackedFace(boundingBox: Rect.fromLTWH(20, 120, 40, 52))],
          imageSize: Size(400, 300),
          mirrored: true,
        ));
        final out = await e.composeCapture(stillPath);
        expect(mirrorAsked, isTrue);
        // Hair: width 60, height 30, centre ~(40, 120 + 16.6 - 15) -> mirrored to x = 360.
        expect(pixelAt(out, 360, 122).r, greaterThan(200));
        expect(pixelAt(out, 40, 122).r, lessThan(60), reason: 'not drawn on the un-mirrored side');
        await e.dispose();
      });
    });

    testWidgets('with no face in view the photo is handed back unchanged (so it is reported, not saved)',
        (tester) async {
      await tester.runAsync(() async {
        final e = engine();
        await e.applyFilter(filter, assetPath: overlayPath);
        e.onFaces(const FaceFrame(faces: [], imageSize: Size(400, 300), mirrored: false));
        expect(await e.composeCapture(stillPath), stillPath);
        await e.dispose();
      });
    });

    testWidgets('without an active filter there is nothing to compose', (tester) async {
      await tester.runAsync(() async {
        final e = engine();
        await expectLater(e.composeCapture(stillPath), throwsA(isA<ArEngineUnavailable>()));
        await e.applyFilter(filter, assetPath: overlayPath);
        await e.applyFilter(null);
        await expectLater(e.composeCapture(stillPath), throwsA(isA<ArEngineUnavailable>()));
        await e.dispose();
      });
    });

    testWidgets('the live overlay draws only while a face is tracked', (tester) async {
      final e = engine();
      await tester.runAsync(() => e.applyFilter(filter, assetPath: overlayPath));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 400,
          height: 300,
          child: Builder(builder: (context) => Stack(fit: StackFit.expand, children: [e.buildOverlay(context)])),
        ),
      ));
      final overlayFinder = find.descendant(of: find.byType(Stack), matching: find.byType(CustomPaint));
      expect(overlayFinder, findsNothing, reason: 'no face yet');

      e.onFaces(frame);
      await tester.pump();
      expect(overlayFinder, findsWidgets);

      e.onFaces(const FaceFrame(faces: [], imageSize: Size(400, 300), mirrored: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(overlayFinder, findsNothing);
      await tester.runAsync(e.dispose);
    });
  });
}
