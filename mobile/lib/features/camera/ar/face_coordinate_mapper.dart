import 'dart:ui';

/// Maps points from upright camera-image space to widget space for a preview
/// shown with `BoxFit.cover` (full-screen, cropped to fill). This is the core
/// of "face-aligned" overlay positioning and scaling.
class FaceCoordinateMapper {
  FaceCoordinateMapper({
    required this.imageSize,
    required this.viewSize,
    required this.mirrored,
  })  : assert(imageSize.width > 0 && imageSize.height > 0),
        _scale = _coverScale(imageSize, viewSize),
        _offsetX = (viewSize.width - imageSize.width * _coverScale(imageSize, viewSize)) / 2,
        _offsetY = (viewSize.height - imageSize.height * _coverScale(imageSize, viewSize)) / 2;

  final Size imageSize;
  final Size viewSize;

  /// Front camera previews are mirrored.
  final bool mirrored;

  final double _scale;
  final double _offsetX;
  final double _offsetY;

  static double _coverScale(Size image, Size view) {
    final sx = view.width / image.width;
    final sy = view.height / image.height;
    return sx > sy ? sx : sy;
  }

  /// Multiplier from image pixels to logical pixels (use to scale overlays).
  double get scale => _scale;

  Offset mapPoint(Offset p) {
    final x = p.dx * _scale + _offsetX;
    final y = p.dy * _scale + _offsetY;
    return Offset(mirrored ? viewSize.width - x : x, y);
  }

  Rect mapRect(Rect r) {
    final a = mapPoint(r.topLeft);
    final b = mapPoint(r.bottomRight);
    return Rect.fromPoints(a, b);
  }
}
