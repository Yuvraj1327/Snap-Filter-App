import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../domain/photo_models.dart';

/// Normalises a raw camera still so the saved photo looks like what the user
/// saw: upright (EXIF orientation baked in, so every gallery shows it the same
/// way) and mirrored for the front camera (the preview is mirrored).
///
/// Heavy decode/encode runs in a background isolate.
class PhotoProcessor {
  const PhotoProcessor();

  /// Returns the path of a processed JPEG, or [rawPath] unchanged when nothing
  /// needed doing (back camera, already upright). The caller owns deleting
  /// whichever file it ends up with.
  Future<String> normalize(String rawPath, {required bool mirror}) async {
    try {
      final bytes = await File(rawPath).readAsBytes();
      final output = await Isolate.run(() => normalizeBytes(bytes, mirror: mirror));
      if (output == null) return rawPath;
      final out = File('${rawPath.replaceFirst(RegExp(r'\.[^./\\]+$'), '')}_n.jpg');
      await out.writeAsBytes(output, flush: true);
      return out.path;
    } on FileSystemException catch (e) {
      final full = (e.osError?.errorCode == 28); // ENOSPC
      throw PhotoFailure(
        full ? PhotoFailureKind.storageFull : PhotoFailureKind.failed,
        full ? 'Not enough free storage to save the photo.' : 'The photo could not be processed.',
      );
    }
  }
}

/// Pure transformation (top-level so it can run in an isolate and be unit
/// tested). Returns null when [input] is already upright and no mirroring is
/// requested; throws [PhotoFailure] when it cannot be decoded.
Uint8List? normalizeBytes(Uint8List input, {required bool mirror}) {
  final orientation = _exifOrientation(input);
  final needsRotation = orientation != null && orientation != 1;
  if (!mirror && !needsRotation) return null;

  final decoded = img.decodeImage(input);
  if (decoded == null) {
    throw const PhotoFailure(PhotoFailureKind.invalidImage, 'The photo could not be read.');
  }
  var image = needsRotation ? img.bakeOrientation(decoded) : decoded;
  if (mirror) image = img.flipHorizontal(image);
  return Uint8List.fromList(img.encodeJpg(image, quality: 95));
}

int? _exifOrientation(Uint8List bytes) {
  try {
    return img.decodeJpgExif(bytes)?.imageIfd.orientation;
  } on Object {
    return null;
  }
}
