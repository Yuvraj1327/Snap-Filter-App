/// Why a photo operation (process, save, pick) failed.
enum PhotoFailureKind {
  /// Gallery/photo-library access refused.
  permissionDenied,

  /// Not enough free storage to write the photo.
  storageFull,

  /// The file is missing, empty or not a complete image.
  invalidImage,

  /// A format the app does not handle (e.g. a video or an unknown type).
  unsupportedFormat,

  /// Anything else.
  failed,
}

class PhotoFailure implements Exception {
  const PhotoFailure(this.kind, this.message);

  final PhotoFailureKind kind;

  /// User-presentable explanation.
  final String message;

  /// The user can fix this only in system settings.
  bool get needsSettings => kind == PhotoFailureKind.permissionDenied;

  @override
  String toString() => 'PhotoFailure($kind): $message';
}

/// A photo written to the device gallery.
class SavedPhoto {
  const SavedPhoto({required this.name, required this.album});

  /// File name used when saving (unique per capture).
  final String name;
  final String album;
}

/// A photo the user picked from the gallery (a copy managed by the picker).
class PickedPhoto {
  const PickedPhoto({required this.path, required this.format});

  final String path;
  final ImageFormat format;
}

enum ImageFormat { jpeg, png, webp, gif, heic }
