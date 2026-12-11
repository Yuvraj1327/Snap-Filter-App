import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../gallery/data/image_validator.dart';
import '../../gallery/domain/photo_models.dart';

enum ProfilePhotoSource { gallery, camera }

/// Chooses a picture for the profile and prepares it for upload.
abstract interface class ProfilePhotoPicker {
  /// A ready-to-upload JPEG, or null if the user dismissed the picker. Throws
  /// [PhotoFailure] for denied access or an unusable file.
  Future<Uint8List?> pick(ProfilePhotoSource source);
}

/// Edge length of the stored picture. Profile photos are shown small and round, so this is
/// plenty, keeps the upload tiny and stays far below the 2 MiB bucket limit.
const profilePhotoSize = 512;

/// Square-crops, resizes and re-encodes as JPEG. Re-encoding also drops EXIF (location,
/// camera, time) from the original. Throws [PhotoFailure] when [bytes] are not a usable image.
Uint8List prepareProfilePhoto(Uint8List bytes) {
  final format = sniffImageFormat(bytes.take(16).toList());
  if (format == null || format == ImageFormat.gif || format == ImageFormat.heic) {
    throw const PhotoFailure(
      PhotoFailureKind.unsupportedFormat,
      'Choose a JPEG, PNG or WebP picture.',
    );
  }
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const PhotoFailure(PhotoFailureKind.invalidImage, 'That picture could not be read.');
  }
  final oriented = img.bakeOrientation(decoded);
  final square = img.copyResizeCropSquare(oriented, size: profilePhotoSize);
  return Uint8List.fromList(img.encodeJpg(square, quality: 85));
}

/// The system photo picker / camera via `image_picker`. No broad storage permission is
/// requested; the camera permission is asked by the system only when "Take photo" is used.
class ImagePickerProfilePhotoPicker implements ProfilePhotoPicker {
  ImagePickerProfilePhotoPicker({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<Uint8List?> pick(ProfilePhotoSource source) async {
    final XFile? file;
    try {
      file = await _picker.pickImage(
        source: source == ProfilePhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      const denied = {
        'camera_access_denied',
        'camera_access_restricted',
        'photo_access_denied',
        'photo_access_restricted',
      };
      if (denied.contains(e.code)) {
        throw const PhotoFailure(PhotoFailureKind.permissionDenied, 'Access was denied.');
      }
      throw const PhotoFailure(PhotoFailureKind.failed, 'The picker could not be opened.');
    }
    if (file == null) return null;
    final bytes = await File(file.path).readAsBytes();
    return compute(prepareProfilePhoto, bytes);
  }
}

