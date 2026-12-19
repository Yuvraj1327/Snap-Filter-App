import '../domain/ar_models.dart';

/// Resolves a filter to its local AR asset file (downloaded from the backend's
/// signed URL and cached). Implemented by `ApiFilterAssetLoader`.
abstract interface class FilterAssetLoader {
  /// Local path of [filter]'s asset. Throws `AppException` (404 when the filter
  /// has been disabled or removed, network errors, ...).
  Future<String> assetPathFor(ArFilter filter);
}

/// Prefix of an [FilterAssetLoader] result that names a picture bundled in the app (a Flutter asset key)
/// instead of a file on disk: `asset:assets/filters/hairstyles/classic_short.webp`.
const bundledFilterAssetPrefix = 'asset:';
