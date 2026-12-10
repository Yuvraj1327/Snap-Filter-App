import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/photo_models.dart';
import 'image_validator.dart';

/// Lets the user choose a photo from the device gallery.
abstract interface class GalleryPicker {
  /// The chosen photo, or null if the user dismissed the picker. Throws
  /// [PhotoFailure] for denied access or an unsupported file.
  Future<PickedPhoto?> pick();
}

/// Uses the system photo picker: Android's Photo Picker / document picker and
/// iOS's PHPicker. No broad storage permission is requested on either OS.
class ImagePickerGalleryPicker implements GalleryPicker {
  ImagePickerGalleryPicker({ImagePicker? picker, bool? isIOS})
      : _picker = picker ?? ImagePicker(),
        _isIOS = isIOS ?? Platform.isIOS;

  final ImagePicker _picker;
  final bool _isIOS;

  @override
  Future<PickedPhoto?> pick() async {
    final XFile? file;
    try {
      file = await _picker.pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    } on PlatformException catch (e) {
      if (e.code == 'photo_access_denied' || e.code == 'photo_access_restricted') {
        throw const PhotoFailure(
          PhotoFailureKind.permissionDenied,
          'Allow photo access in Settings to choose a picture from your gallery.',
        );
      }
      throw const PhotoFailure(PhotoFailureKind.failed, 'The gallery could not be opened.');
    }
    if (file == null) return null;

    final format = await _sniff(file.path);
    final supported = format != null && (format != ImageFormat.heic || _isIOS);
    if (!supported) {
      throw const PhotoFailure(
        PhotoFailureKind.unsupportedFormat,
        'That file type is not supported. Choose a JPEG, PNG, WebP or GIF photo.',
      );
    }
    return PickedPhoto(path: file.path, format: format);
  }

  Future<ImageFormat?> _sniff(String path) async {
    try {
      final raf = await File(path).open();
      try {
        return sniffImageFormat(await raf.read(16));
      } finally {
        await raf.close();
      }
    } on FileSystemException {
      return null;
    }
  }
}
