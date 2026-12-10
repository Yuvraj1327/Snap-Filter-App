import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 4x2 image: left half red, right half blue. Distinguishable after mirroring
/// or rotating.
img.Image twoColourImage({int? exifOrientation}) {
  final image = img.Image(width: 4, height: 2);
  for (var y = 0; y < 2; y++) {
    for (var x = 0; x < 4; x++) {
      image.setPixelRgb(x, y, x < 2 ? 255 : 0, 0, x < 2 ? 0 : 255);
    }
  }
  if (exifOrientation != null) {
    image.exif.imageIfd.orientation = exifOrientation;
  }
  return image;
}

Uint8List jpegBytes({int? exifOrientation}) =>
    Uint8List.fromList(img.encodeJpg(twoColourImage(exifOrientation: exifOrientation), quality: 100));

Uint8List pngBytes() => Uint8List.fromList(img.encodePng(twoColourImage()));

File writeTemp(Directory dir, String name, List<int> bytes) =>
    File('${dir.path}/$name')..writeAsBytesSync(bytes);

/// True when the pixel is clearly red / blue (JPEG is lossy).
bool isRed(img.Pixel p) => p.r > 180 && p.b < 90;
bool isBlue(img.Pixel p) => p.b > 180 && p.r < 90;
