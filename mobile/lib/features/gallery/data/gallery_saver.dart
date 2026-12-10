import 'dart:io';

import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../utils/app_logger.dart';
import '../domain/photo_models.dart';
import 'image_validator.dart';

/// Writes finished photos to the device gallery. Never uploads anywhere.
abstract interface class GallerySaver {
  /// Saves the image at [path] and returns what was written. Throws
  /// [PhotoFailure]. Does not delete [path].
  Future<SavedPhoto> save(String path);

  /// Opens the system photo app (previously saved photos).
  Future<void> openGallery();
}

/// Album (iOS) / folder under Pictures (Android) used for saved photos.
const String galleryAlbumName = 'Snap Filter App';

/// [GallerySaver] backed by the `gal` plugin:
///  * Android 10+: MediaStore insert; no storage permission is needed.
///  * Android 9 and below: needs WRITE_EXTERNAL_STORAGE (declared with
///    maxSdkVersion=29); gal asks for it.
///  * iOS: add-only photo-library access (NSPhotoLibraryAddUsageDescription).
class GalGallerySaver implements GallerySaver {
  GalGallerySaver({
    Future<Directory> Function()? tempDirectory,
    DateTime Function()? clock,
  })  : _tempDirectory = tempDirectory ?? getTemporaryDirectory,
        _clock = clock ?? DateTime.now;

  final Future<Directory> Function() _tempDirectory;
  final DateTime Function() _clock;
  int _sequence = 0;

  @override
  Future<SavedPhoto> save(String path) async {
    final format = await validateImageFile(path);
    await _ensureAccess();

    final name = _uniqueName(format == ImageFormat.png ? 'png' : 'jpg');
    // The gallery names the entry after the file, so hand it a uniquely named
    // copy; this also keeps the caller's file untouched.
    final dir = await _tempDirectory();
    final staged = File(p.join(dir.path, name));
    try {
      await File(path).copy(staged.path);
      await Gal.putImage(staged.path, album: galleryAlbumName);
      return SavedPhoto(name: name, album: galleryAlbumName);
    } on GalException catch (e) {
      throw _map(e);
    } on FileSystemException catch (e) {
      final full = e.osError?.errorCode == 28;
      throw PhotoFailure(
        full ? PhotoFailureKind.storageFull : PhotoFailureKind.failed,
        full ? 'Not enough free storage to save the photo.' : 'The photo could not be saved.',
      );
    } finally {
      try {
        if (await staged.exists()) await staged.delete();
      } on Object catch (e) {
        AppLogger.error('Could not delete staged photo', e);
      }
    }
  }

  @override
  Future<void> openGallery() async {
    try {
      await Gal.open();
    } on GalException catch (e) {
      throw _map(e);
    }
  }

  Future<void> _ensureAccess() async {
    try {
      if (await Gal.hasAccess(toAlbum: true)) return;
      if (await Gal.requestAccess(toAlbum: true)) return;
    } on GalException catch (e) {
      throw _map(e);
    }
    throw const PhotoFailure(
      PhotoFailureKind.permissionDenied,
      'Allow photo access in Settings to save pictures to your gallery.',
    );
  }

  String _uniqueName(String extension) {
    final t = _clock();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
    final ms = t.millisecond.toString().padLeft(3, '0');
    // The sequence keeps two saves within the same millisecond distinct.
    return 'SnapFilter_${stamp}_$ms${_sequence++ % 100}.$extension';
  }

  PhotoFailure _map(GalException e) => switch (e.type) {
        GalExceptionType.accessDenied => const PhotoFailure(
            PhotoFailureKind.permissionDenied,
            'Allow photo access in Settings to save pictures to your gallery.',
          ),
        GalExceptionType.notEnoughSpace => const PhotoFailure(
            PhotoFailureKind.storageFull,
            'Not enough free storage to save the photo.',
          ),
        GalExceptionType.notSupportedFormat => const PhotoFailure(
            PhotoFailureKind.unsupportedFormat,
            'This photo format cannot be saved.',
          ),
        GalExceptionType.unexpected => const PhotoFailure(
            PhotoFailureKind.failed,
            'The photo could not be saved.',
          ),
      };
}
