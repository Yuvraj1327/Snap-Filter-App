import 'dart:io';
import 'dart:typed_data';

import '../domain/photo_models.dart';

/// Identifies an image by its leading bytes (file extensions lie; pickers hand
/// out cache copies with arbitrary names). Returns null when unrecognised.
ImageFormat? sniffImageFormat(List<int> head) {
  bool starts(List<int> sig, [int offset = 0]) {
    if (head.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (head[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (starts(const [0xFF, 0xD8, 0xFF])) return ImageFormat.jpeg;
  if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return ImageFormat.png;
  if (starts(const [0x52, 0x49, 0x46, 0x46]) && starts(const [0x57, 0x45, 0x42, 0x50], 8)) {
    return ImageFormat.webp;
  }
  if (starts(const [0x47, 0x49, 0x46, 0x38])) return ImageFormat.gif;
  // ISO-BMFF: "ftyp" at offset 4 with a HEIF-family brand.
  if (starts(const [0x66, 0x74, 0x79, 0x70], 4) && head.length >= 12) {
    final brand = String.fromCharCodes(head.sublist(8, 12));
    if (const {'heic', 'heix', 'heim', 'heis', 'hevc', 'hevx', 'mif1', 'msf1'}.contains(brand)) {
      return ImageFormat.heic;
    }
  }
  return null;
}

/// Confirms [path] is a complete, non-empty JPEG or PNG: the formats the app
/// writes to the gallery. Guards against saving a truncated capture.
Future<ImageFormat> validateImageFile(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw const PhotoFailure(PhotoFailureKind.invalidImage, 'The photo file is missing.');
  }
  final length = await file.length();
  if (length < 16) {
    throw const PhotoFailure(PhotoFailureKind.invalidImage, 'The photo file is empty.');
  }
  final raf = await file.open();
  try {
    final head = await raf.read(16);
    final format = sniffImageFormat(head);
    if (format != ImageFormat.jpeg && format != ImageFormat.png) {
      throw const PhotoFailure(
        PhotoFailureKind.unsupportedFormat,
        'Only JPEG and PNG photos can be saved.',
      );
    }
    // Tail check: JPEG ends FFD9 (allowing trailing zero padding), PNG ends with IEND.
    final tailLen = length < 64 ? length : 64;
    await raf.setPosition(length - tailLen);
    final tail = Uint8List.fromList(await raf.read(tailLen));
    var end = tail.length;
    while (end > 0 && tail[end - 1] == 0) {
      end--;
    }
    final complete = format == ImageFormat.jpeg
        ? end >= 2 && tail[end - 2] == 0xFF && tail[end - 1] == 0xD9
        : String.fromCharCodes(tail).contains('IEND');
    if (!complete) {
      throw const PhotoFailure(PhotoFailureKind.invalidImage, 'The photo is incomplete.');
    }
    return format!;
  } finally {
    await raf.close();
  }
}
