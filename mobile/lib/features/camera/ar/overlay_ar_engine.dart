import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

import '../../../utils/app_logger.dart';
import '../data/filter_asset_loader.dart' show bundledFilterAssetPrefix;
import '../domain/ar_models.dart';
import '../domain/face_models.dart';
import 'ar_engine.dart';
import 'face_coordinate_mapper.dart';
import 'overlay_placement.dart';

/// Normalises a raw still (upright, mirrored for the front camera); see `PhotoProcessor.normalize`.
typedef NormalizePhoto = Future<String> Function(String rawPath, {required bool mirror});

/// A free 2D AR engine: a filter is a picture with a transparent background (PNG or WebP) that is
/// drawn on the live preview and into the saved photo, following the face the tracker finds.
///
/// It suits hair, beards, glasses, caps and similar flat items. It is not a 3D face-mesh engine:
/// it cannot do masks that bend with the face, depth, or animated lenses.
///
/// Asset format: an upright, front-facing picture with a transparent background, cropped tightly
/// around the item. Where it sits follows the words in the filter's category / name (see
/// [overlayAnchorFor]); anything else is treated as hair.
class OverlayArEngine implements ArEngine {
  OverlayArEngine({required NormalizePhoto normalize}) : _normalize = normalize;

  final NormalizePhoto _normalize;

  ui.Image? _image;
  OverlayAnchor _anchor = OverlayAnchor.hair;
  OverlayFit? _fit;
  FaceFrame _frame = FaceFrame.empty;
  final _view = ValueNotifier<_OverlayView?>(null);

  @override
  ArCapabilities get capabilities => const ArCapabilities(
        engineName: '2D overlay (ML Kit face tracking)',
        faceLandmarks2d: true,
        faceMesh3d: false,
        customFilters: true,
        rendersFilters: true,
        compositesCapture: true,
        multiFace: false,
        note: 'Draws transparent PNG/WebP pictures on the face. No 3D mesh or animated lenses.',
      );

  @override
  Future<void> initialize() async {}

  @override
  Future<void> applyFilter(ArFilter? filter, {String? assetPath}) async {
    if (filter == null) {
      _clear();
      return;
    }
    if (assetPath == null) throw const FormatException('No asset file for the filter');
    final ui.Image decoded;
    try {
      final bytes = await _readAsset(assetPath);
      final codec = await ui.instantiateImageCodec(bytes);
      decoded = (await codec.getNextFrame()).image;
      codec.dispose();
    } on Object catch (e) {
      // Not a picture this engine understands (e.g. a vendor effect file): the camera reports that
      // the filter could not be applied and keeps the previous one.
      AppLogger.error('Filter asset is not a usable image', e);
      throw const FormatException('The filter file is not a PNG/WebP image');
    }
    _image?.dispose();
    _image = decoded;
    _anchor = overlayAnchorFor(categoryName: filter.categoryName, name: filter.name);
    _fit = filter.fit;
    _publish();
  }

  /// A picture bundled with the app (`asset:` prefix, works offline) or a downloaded file.
  static Future<Uint8List> _readAsset(String path) async {
    if (path.startsWith(bundledFilterAssetPrefix)) {
      final data = await rootBundle.load(path.substring(bundledFilterAssetPrefix.length));
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    return File(path).readAsBytes();
  }

  void _clear() {
    _image?.dispose();
    _image = null;
    _view.value = null;
  }

  @override
  void onFaces(FaceFrame frame) {
    _frame = frame;
    if (_image != null) _publish();
  }

  OverlayPlacement? _currentPlacement() {
    final image = _image;
    final face = primaryFace(_frame);
    if (image == null || face == null || _frame.imageSize.isEmpty) return null;
    return placeOverlay(face, _anchor, image.height / image.width, fit: _fit);
  }

  void _publish() {
    final image = _image;
    final placement = _currentPlacement();
    _view.value = (image == null || placement == null)
        ? null
        : _OverlayView(image: image, placement: placement, imageSize: _frame.imageSize, mirrored: _frame.mirrored);
  }

  @override
  Widget buildOverlay(BuildContext context) => IgnorePointer(
        child: ValueListenableBuilder<_OverlayView?>(
          valueListenable: _view,
          builder: (context, view, _) => view == null
              ? const SizedBox.expand()
              // Short glide between tracker updates (about 10-15 a second) so the picture does not jump.
              : TweenAnimationBuilder<OverlayPlacement>(
                  tween: _PlacementTween(end: view.placement),
                  duration: const Duration(milliseconds: 90),
                  builder: (context, placement, _) => CustomPaint(
                    size: Size.infinite,
                    painter: _OverlayPainter(view.image, placement, view.imageSize, view.mirrored),
                  ),
                ),
        ),
      );

  @override
  Future<String> composeCapture(String photoPath) async {
    final overlay = _image;
    if (overlay == null) {
      throw const ArEngineUnavailable('No filter is active.');
    }
    final placement = _currentPlacement();
    // No face in view: nothing was drawn on the preview. Handing the photo back unchanged makes the
    // camera report "filter not applied" instead of saving a plain photo as a filtered one.
    if (placement == null) return photoPath;

    final frame = _frame;
    final normalized = await _normalize(photoPath, mirror: frame.mirrored);
    try {
      final codec = await ui.instantiateImageCodec(await File(normalized).readAsBytes());
      final base = (await codec.getNextFrame()).image;
      codec.dispose();
      try {
        final jpg = await _composite(base, overlay, placement, frame);
        final out = File('${photoPath.replaceFirst(RegExp(r'\.[^./\\]+$'), '')}_ar.jpg');
        await out.writeAsBytes(jpg, flush: true);
        return out.path;
      } finally {
        base.dispose();
      }
    } finally {
      if (normalized != photoPath) {
        try {
          await File(normalized).delete();
        } on Object {
          // Temporary file; the OS cleans the cache directory.
        }
      }
    }
  }

  /// Draws [overlay] on [base] where the preview showed it and returns the JPEG bytes.
  Future<Uint8List> _composite(
    ui.Image base,
    ui.Image overlay,
    OverlayPlacement placement,
    FaceFrame frame,
  ) async {
    final w = base.width.toDouble();
    final h = base.height.toDouble();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(base, Offset.zero, Paint());
    // The still has the camera's field of view, only more pixels: the same cover mapping as the preview.
    final mapper = FaceCoordinateMapper(imageSize: frame.imageSize, viewSize: Size(w, h), mirrored: frame.mirrored);
    paintOverlay(canvas, overlay, placement, mapper);
    final picture = recorder.endRecording();
    final composed = await picture.toImage(base.width, base.height);
    picture.dispose();
    try {
      final data = await composed.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw const FormatException('Could not read the composed photo');
      final rgba = data.buffer.asUint8List();
      final width = base.width;
      final height = base.height;
      return await Isolate.run(() {
        final image = img.Image.fromBytes(
          width: width,
          height: height,
          bytes: rgba.buffer,
          numChannels: 4,
          order: img.ChannelOrder.rgba,
        );
        return Uint8List.fromList(img.encodeJpg(image, quality: 92));
      });
    } finally {
      composed.dispose();
    }
  }

  @override
  Future<void> dispose() async {
    _clear();
    _view.dispose();
  }
}

/// Draws [image] at [placement] (camera-image coordinates) through [mapper].
void paintOverlay(Canvas canvas, ui.Image image, OverlayPlacement placement, FaceCoordinateMapper mapper) {
  final center = mapper.mapPoint(placement.center);
  final w = placement.width * mapper.scale;
  final h = placement.height * mapper.scale;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  // Mirroring flips left and right, so a clockwise tilt becomes counter-clockwise.
  canvas.rotate(mapper.mirrored ? -placement.angle : placement.angle);
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Rect.fromCenter(center: Offset.zero, width: w, height: h),
    Paint()..filterQuality = FilterQuality.medium,
  );
  canvas.restore();
}

class _OverlayView {
  const _OverlayView({
    required this.image,
    required this.placement,
    required this.imageSize,
    required this.mirrored,
  });

  final ui.Image image;
  final OverlayPlacement placement;
  final Size imageSize;
  final bool mirrored;
}

class _PlacementTween extends Tween<OverlayPlacement> {
  _PlacementTween({required OverlayPlacement end}) : super(end: end);

  @override
  OverlayPlacement lerp(double t) => begin == null ? end! : OverlayPlacement.lerp(begin!, end!, t);
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.image, this.placement, this.imageSize, this.mirrored);

  final ui.Image image;
  final OverlayPlacement placement;
  final Size imageSize;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || imageSize.isEmpty) return;
    paintOverlay(
      canvas,
      image,
      placement,
      FaceCoordinateMapper(imageSize: imageSize, viewSize: size, mirrored: mirrored),
    );
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.placement != placement || old.image != image || old.imageSize != imageSize || old.mirrored != mirrored;
}
