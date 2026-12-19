// Renders the 15 original filter overlays, their thumbnails and a preview sheet as PNGs under
// build/filter_art/. tool/build_filter_assets.sh runs this and converts the results to WebP.
//
//   flutter test tool/filter_art/generate_filter_art_test.dart
//
// It is not part of the app and not picked up by `flutter test` (it lives outside test/).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/camera/ar/overlay_placement.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';

import 'art_kit.dart';
import 'avatar.dart';
import 'beard_styles.dart';
import 'hair_styles.dart';

class _Spec {
  _Spec(this.id, this.canvas, this.paint, {this.fit, this.isBeard = false});

  final String id;
  final ArtCanvas canvas;
  final void Function(ui.Canvas, ArtCanvas) paint;
  final OverlayFit? fit;
  final bool isBeard;
}

final _specs = <_Spec>[
  _Spec('classic_short', ArtCanvas.hair(height: 1000), paintClassicShort),
  _Spec('textured_crop', ArtCanvas.hair(height: 1000), paintTexturedCrop),
  _Spec('side_part', ArtCanvas.hair(height: 1000), paintSidePart),
  _Spec('modern_quiff', ArtCanvas.hair(height: 1000), paintModernQuiff),
  _Spec('pompadour', ArtCanvas.hair(height: 1100), paintPompadour),
  _Spec('undercut', ArtCanvas.hair(height: 1000), paintUndercut),
  _Spec('slick_back', ArtCanvas.hair(height: 1000), paintSlickBack),
  _Spec('curly_top', ArtCanvas.hair(height: 1000), paintCurlyTop),
  _Spec('wavy_medium', ArtCanvas.hair(height: 1300, edge: 0.62), paintWavyMedium, fit: const OverlayFit(edge: 0.62)),
  _Spec('long_layered', ArtCanvas.hair(height: 1750, edge: 1.12), paintLongLayered, fit: const OverlayFit(edge: 1.12)),
  _Spec('light_stubble', ArtCanvas.beard(height: 600), paintLightStubble, isBeard: true),
  _Spec('short_boxed_beard', ArtCanvas.beard(height: 600), paintShortBoxed, isBeard: true),
  _Spec('full_beard', ArtCanvas.beard(height: 600), paintFullBeard, isBeard: true),
  _Spec('goatee', ArtCanvas.beard(height: 600), paintGoatee, isBeard: true),
  _Spec('mustache', ArtCanvas.beard(height: 600), paintMustache, isBeard: true),
];

const _hairScale = 0.6;
const _beardScale = 0.5;
const _thumb = 192.0;

/// The template face, in the same units the art is drawn in.
final _face = TrackedFace(
  boundingBox: const ui.Rect.fromLTWH(-500, 0, 1000, 1300),
  points: const {
    FacePoint.leftEye: ui.Offset(175, 520),
    FacePoint.rightEye: ui.Offset(-175, 520),
    FacePoint.noseBase: ui.Offset(0, 845),
    FacePoint.leftMouth: ui.Offset(135, 1014),
    FacePoint.rightMouth: ui.Offset(-135, 1014),
    FacePoint.bottomMouth: ui.Offset(0, 1050),
  },
);

Future<ui.Image> _render(_Spec s) {
  final scale = s.isBeard ? _beardScale : _hairScale;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(scale);
  s.paint(canvas, s.canvas);
  return recorder.endRecording().toImage((s.canvas.width * scale).round(), (s.canvas.height * scale).round());
}

Future<void> _writePng(ui.Image image, String path) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(path)..createSync(recursive: true);
  file.writeAsBytesSync(data!.buffer.asUint8List());
}

void _paintThumb(ui.Canvas canvas, _Spec s, ui.Image overlay) {
  canvas.save();
  canvas.clipRRect(ui.RRect.fromRectAndRadius(const ui.Rect.fromLTWH(0, 0, _thumb, _thumb), const ui.Radius.circular(24)));
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, _thumb, _thumb),
    ui.Paint()
      ..shader = ui.Gradient.linear(ui.Offset.zero, const ui.Offset(0, _thumb), [const ui.Color(0xFF2D3446), const ui.Color(0xFF171B26)]),
  );
  final scale = s.isBeard ? 0.17 : 0.095;
  final ty = s.isBeard ? -70.0 : 62.0;
  canvas.translate(_thumb / 2, ty);
  canvas.scale(scale);
  paintAvatar(canvas);
  final anchor = s.isBeard ? OverlayAnchor.beard : OverlayAnchor.hair;
  final place = placeOverlay(_face, anchor, overlay.height / overlay.width, fit: s.fit);
  canvas.save();
  canvas.translate(place.center.dx, place.center.dy);
  canvas.rotate(place.angle);
  canvas.drawImageRect(
    overlay,
    ui.Rect.fromLTWH(0, 0, overlay.width.toDouble(), overlay.height.toDouble()),
    ui.Rect.fromCenter(center: ui.Offset.zero, width: place.width, height: place.height),
    ui.Paint()..filterQuality = ui.FilterQuality.high,
  );
  canvas.restore();
  canvas.restore();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render the 15 filter overlays, thumbnails and the preview sheet', () async {
    const out = 'build/filter_art';
    final thumbs = <ui.Image>[];
    for (final s in _specs) {
      final overlay = await _render(s);
      await _writePng(overlay, '$out/${s.isBeard ? 'beards' : 'hairstyles'}/${s.id}.png');

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      _paintThumb(canvas, s, overlay);
      final thumb = await recorder.endRecording().toImage(_thumb.round(), _thumb.round());
      await _writePng(thumb, '$out/thumbs/${s.id}.png');
      thumbs.add(thumb);
    }

    // Preview sheet: 5 columns x 3 rows.
    const cols = 5;
    const pad = 12.0;
    final rows = (thumbs.length / cols).ceil();
    final sheetW = cols * (_thumb + pad) + pad;
    final sheetH = rows * (_thumb + pad) + pad;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..drawRect(ui.Rect.fromLTWH(0, 0, sheetW, sheetH), ui.Paint()..color = const ui.Color(0xFF0E1118));
    for (var i = 0; i < thumbs.length; i++) {
      canvas.drawImage(thumbs[i], ui.Offset(pad + (i % cols) * (_thumb + pad), pad + (i ~/ cols) * (_thumb + pad)), ui.Paint());
    }
    final sheet = await recorder.endRecording().toImage(sheetW.round(), sheetH.round());
    await _writePng(sheet, '$out/preview_sheet.png');
  });
}
