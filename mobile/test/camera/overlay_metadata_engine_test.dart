import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snap_filter_app/features/camera/ar/overlay_ar_engine.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';
import 'package:snap_filter_app/features/camera/domain/filter_placement.dart';

/// The overlay engine with automatic placement metadata: composition, loss / out-of-frame handling,
/// and that filters WITHOUT metadata keep using the built-in layout.
void main() {
  late Directory dir;
  late String overlayPath;
  late String stillPath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('overlay_meta_test');
    overlayPath = '${dir.path}/filter.png';
    File(overlayPath).writeAsBytesSync(img.encodePng(img.Image(width: 100, height: 50)..clear(img.ColorRgba8(255, 0, 0, 255))));
    stillPath = '${dir.path}/still.jpg';
    File(stillPath).writeAsBytesSync(
      img.encodeJpg(img.Image(width: 400, height: 300)..clear(img.ColorRgba8(0, 200, 0, 255)), quality: 100),
    );
  });

  tearDown(() => dir.deleteSync(recursive: true));

  OverlayArEngine engine() => OverlayArEngine(normalize: (path, {required mirror}) async => path);

  final placement = FilterPlacement.tryParse({
    'v': 2, 'kind': 'hair', 'aspect': 0.5, 'anchor': [0.5, 0.5], 'ref_w': 0.8, 'ref': 'opening', 'target': 0.875,
  })!;
  final withMeta = ArFilter(id: 'auto', name: 'Auto', categoryName: 'Hairstyles', placement: placement);
  const withoutMeta = ArFilter(id: 'old', name: 'Old', categoryName: 'Hairstyles');

  // Face box 200x260 at (100,100) in a 400x300 image.
  const frame = FaceFrame(
    faces: [TrackedFace(boundingBox: Rect.fromLTWH(100, 100, 200, 260))],
    imageSize: Size(400, 300),
    mirrored: false,
  );
  const empty = FaceFrame(faces: [], imageSize: Size(400, 300), mirrored: false);

  img.Pixel pixelAt(String path, int x, int y) => img.decodeJpg(File(path).readAsBytesSync())!.getPixel(x, y);

  testWidgets('composes the picture where the metadata puts it: anchored on the forehead, sized by the face', (tester) async {
    await tester.runAsync(() async {
      final e = engine();
      await e.applyFilter(withMeta, assetPath: overlayPath);
      e.onFaces(frame);
      final out = await e.composeCapture(stillPath);
      expect(out, isNot(stillPath));
      // Width = 200 * 0.875 / 0.8 = 218.75, height 109.4; anchor (centre of the picture) at
      // (200, 100 + 0.085 * 260 = 122.1): so x 91..309, y 67..177 is covered.
      expect(pixelAt(out, 200, 122).r, greaterThan(200));
      expect(pixelAt(out, 100, 100).r, greaterThan(200));
      expect(pixelAt(out, 300, 150).r, greaterThan(200));
      expect(pixelAt(out, 85, 122).g, greaterThan(150), reason: 'left of the picture is untouched');
      expect(pixelAt(out, 200, 190).g, greaterThan(150), reason: 'below the picture is untouched');
      expect(pixelAt(out, 200, 60).g, greaterThan(150), reason: 'above the picture is untouched');
      await e.dispose();
    });
  });

  testWidgets('a turned head moves the composited picture the way the skull moves', (tester) async {
    await tester.runAsync(() async {
      Future<int> firstRedColumn(TrackedFace face) async {
        final e = engine();
        await e.applyFilter(withMeta, assetPath: overlayPath);
        e.onFaces(FaceFrame(faces: [face], imageSize: const Size(400, 300), mirrored: false));
        final out = await e.composeCapture(stillPath);
        await e.dispose();
        final jpg = img.decodeJpg(File(out).readAsBytesSync())!;
        for (var x = 0; x < jpg.width; x++) {
          if (jpg.getPixel(x, 122).r > 200) return x;
        }
        return -1;
      }

      const box = Rect.fromLTWH(100, 100, 200, 260);
      const eyes = {FacePoint.leftEye: Offset(235, 190), FacePoint.rightEye: Offset(165, 190)};
      final front = await firstRedColumn(const TrackedFace(boundingBox: box, points: {...eyes, FacePoint.noseBase: Offset(200, 245)}));
      final turned = await firstRedColumn(
        const TrackedFace(boundingBox: box, points: {...eyes, FacePoint.noseBase: Offset(222, 245)}, headYaw: 30),
      );
      expect(front, greaterThan(0));
      expect(turned, isNot(front), reason: 'yaw changes the layout');
    });
  });

  testWidgets('the picture is held through a short dropout, then fades out and is not composed', (tester) async {
    await tester.runAsync(() async {
      final e = engine();
      await e.applyFilter(withMeta, assetPath: overlayPath);
      e.onFaces(frame);
      e.onFaces(empty); // one missed frame: held
      expect(await e.composeCapture(stillPath), isNot(stillPath));

      await Future<void>.delayed(const Duration(milliseconds: 600));
      e.onFaces(empty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(await e.composeCapture(stillPath), stillPath, reason: 'faded out: reported, not saved as filtered');
      await e.dispose();
    });
  });

  testWidgets('a face that is mostly outside the frame is treated as out of frame', (tester) async {
    await tester.runAsync(() async {
      final e = engine();
      await e.applyFilter(withMeta, assetPath: overlayPath);
      e.onFaces(const FaceFrame(
        faces: [TrackedFace(boundingBox: Rect.fromLTWH(-150, 100, 200, 260))],
        imageSize: Size(400, 300),
        mirrored: false,
      ));
      expect(await e.composeCapture(stillPath), stillPath);
      await e.dispose();
    });
  });

  testWidgets('a face that comes back after an absence appears at once, not gliding in from the old spot', (tester) async {
    await tester.runAsync(() async {
      final e = engine();
      await e.applyFilter(withMeta, assetPath: overlayPath);
      e.onFaces(frame);
      e.onFaces(empty);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      const moved = FaceFrame(
        faces: [TrackedFace(boundingBox: Rect.fromLTWH(20, 40, 100, 130))],
        imageSize: Size(400, 300),
        mirrored: false,
      );
      e.onFaces(moved);
      final out = await e.composeCapture(stillPath);
      // Anchor at (70, 40 + 0.085*130 = 51); picture 109 wide: covers the new face, not the old one.
      expect(pixelAt(out, 70, 51).r, greaterThan(200));
      expect(pixelAt(out, 300, 150).g, greaterThan(150));
      await e.dispose();
    });
  });

  testWidgets('a front-camera photo is mirrored and the picture placed mirrored', (tester) async {
    await tester.runAsync(() async {
      final e = engine();
      await e.applyFilter(withMeta, assetPath: overlayPath);
      e.onFaces(const FaceFrame(
        faces: [TrackedFace(boundingBox: Rect.fromLTWH(20, 120, 40, 52))],
        imageSize: Size(400, 300),
        mirrored: true,
      ));
      final out = await e.composeCapture(stillPath);
      // Face centre x = 40 -> mirrored to 360.
      expect(pixelAt(out, 360, 126).r, greaterThan(200));
      expect(pixelAt(out, 40, 126).r, lessThan(60));
      await e.dispose();
    });
  });

  testWidgets('filters without metadata keep the built-in layout (and switching back and forth works)', (tester) async {
    await tester.runAsync(() async {
      final e = engine();
      await e.applyFilter(withoutMeta, assetPath: overlayPath);
      e.onFaces(frame);
      // Built-in hair layout: 300 x 150, bottom edge at 183.2 -> centre y 108.2 (as in the legacy tests).
      final legacy = await e.composeCapture(stillPath);
      expect(pixelAt(legacy, 200, 108).r, greaterThan(200));
      expect(pixelAt(legacy, 60, 100).r, greaterThan(200), reason: 'legacy is 300 wide: covers x 50..350');

      await e.applyFilter(withMeta, assetPath: overlayPath);
      e.onFaces(frame);
      final auto = await e.composeCapture(stillPath);
      expect(pixelAt(auto, 60, 100).g, greaterThan(150), reason: 'metadata layout is 219 wide: starts at x 91');

      await e.applyFilter(withoutMeta, assetPath: overlayPath);
      e.onFaces(empty);
      // The legacy layout has no hold/fade: no face means no overlay at once.
      expect(await e.composeCapture(stillPath), stillPath);
      await e.dispose();
    });
  });

  testWidgets('the live overlay paints with metadata and clears when the filter is removed', (tester) async {
    final e = engine();
    await tester.runAsync(() => e.applyFilter(withMeta, assetPath: overlayPath));
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 400,
        height: 300,
        child: Builder(builder: (context) => Stack(fit: StackFit.expand, children: [e.buildOverlay(context)])),
      ),
    ));
    final painted = find.descendant(of: find.byType(Stack), matching: find.byType(CustomPaint));
    expect(painted, findsNothing);
    e.onFaces(frame);
    await tester.pump();
    expect(painted, findsWidgets);
    await tester.pump(const Duration(milliseconds: 100)); // let the glide finish: paints without error
    await tester.runAsync(() => e.applyFilter(null));
    await tester.pump();
    expect(painted, findsNothing);
    await tester.runAsync(e.dispose);
  });
}
