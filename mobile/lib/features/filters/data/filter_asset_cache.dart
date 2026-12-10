import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../core/errors/app_exception.dart';
import '../../../models/filter_models.dart';
import '../../../utils/app_logger.dart';

/// Downloads [url] into [destination]. Throws on any failure.
typedef AssetDownload = Future<void> Function(String url, File destination);

/// Disk cache for filter AR assets, so a filter is downloaded once per version
/// and 150 filters are never held (or fetched) at once.
///
/// - Format-agnostic: stores whatever the AR SDK's asset files are.
/// - Keyed by filter id + backend `version`, so an edited filter is re-fetched
///   and its old file removed.
/// - Bounded: least-recently-used files are evicted past [maxEntries] / [maxBytes].
/// - Atomic: downloads go to a `.part` file that is renamed only when complete,
///   so a crash or dropped connection can never leave a corrupt asset behind.
class FilterAssetCache {
  FilterAssetCache({
    required this.resolveDirectory,
    required this.download,
    this.maxEntries = 12,
    this.maxBytes = 150 * 1024 * 1024,
  });

  /// Where cached files live (resolved lazily, e.g. from `path_provider`).
  final Future<Directory> Function() resolveDirectory;
  final AssetDownload download;
  final int maxEntries;
  final int maxBytes;

  final _inFlight = <String, Future<File>>{};

  /// Local file for the asset described by [access], downloading it if needed.
  Future<File> fetch(FilterAssetAccess access) {
    final key = _fileName(access);
    return _inFlight.putIfAbsent(key, () async {
      try {
        return await _fetch(access, key);
      } finally {
        unawaited(_inFlight.remove(key));
      }
    });
  }

  Future<File> _fetch(FilterAssetAccess access, String name) async {
    final directory = await _directory();
    final target = File(p.join(directory.path, name));

    if (await target.exists() && await target.length() > 0) {
      await target.setLastModified(DateTime.now()); // mark as recently used
      return target;
    }

    final partial = File('${target.path}.part');
    try {
      if (await partial.exists()) await partial.delete();
      await download(access.url, partial);
      if (!await partial.exists() || await partial.length() == 0) {
        throw const AppException(
          code: 'asset_download_failed',
          message: 'The filter file could not be downloaded.',
        );
      }
      await partial.rename(target.path);
    } on AppException {
      await _quietDelete(partial);
      rethrow;
    } on DioException catch (e) {
      await _quietDelete(partial);
      AppLogger.error('Filter asset download failed', e);
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          throw const AppException.timeout();
        case DioExceptionType.connectionError:
          throw const AppException.network();
        default:
          throw const AppException(
            code: 'asset_download_failed',
            message: 'The filter file could not be downloaded.',
          );
      }
    } on Object catch (e) {
      await _quietDelete(partial);
      AppLogger.error('Filter asset download failed', e);
      throw const AppException(
        code: 'asset_download_failed',
        message: 'The filter file could not be downloaded. Check your connection.',
      );
    }

    await _removeOldVersions(directory, access.filterId, keep: name);
    await _evict(directory, keep: name);
    return target;
  }

  /// Removes every cached asset.
  Future<void> clear() async {
    final directory = await resolveDirectory();
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  Future<Directory> _directory() async {
    final directory = await resolveDirectory();
    await directory.create(recursive: true);
    return directory;
  }

  // Layout: `<filterId>__<version>`; both parts sanitised for file systems.
  static String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9\-]'), '-');
  static String _fileName(FilterAssetAccess a) => '${_safe(a.filterId)}__${_safe(a.version)}';

  Future<void> _removeOldVersions(Directory directory, String filterId, {required String keep}) async {
    final prefix = '${_safe(filterId)}__';
    await for (final entity in directory.list()) {
      final name = p.basename(entity.path);
      if (entity is File && name.startsWith(prefix) && name != keep && !name.endsWith('.part')) {
        await _quietDelete(entity);
      }
    }
  }

  Future<void> _evict(Directory directory, {required String keep}) async {
    final files = <({File file, DateTime used, int size})>[];
    await for (final entity in directory.list()) {
      if (entity is File && !entity.path.endsWith('.part')) {
        final stat = await entity.stat();
        files.add((file: entity, used: stat.modified, size: stat.size));
      }
    }
    files.sort((a, b) => a.used.compareTo(b.used)); // oldest first
    var count = files.length;
    var bytes = files.fold<int>(0, (sum, f) => sum + f.size);
    for (final f in files) {
      if (count <= maxEntries && bytes <= maxBytes) break;
      if (p.basename(f.file.path) == keep) continue;
      await _quietDelete(f.file);
      count--;
      bytes -= f.size;
    }
  }

  Future<void> _quietDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on Object catch (e) {
      AppLogger.error('Could not delete cache file', e);
    }
  }
}

/// [AssetDownload] over HTTP using a dedicated Dio. Deliberately separate from
/// the API client: signed storage URLs must never receive the user's bearer token.
AssetDownload dioAssetDownload({Dio? dio}) {
  final client = dio ??
      Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
      ));
  return (url, destination) async {
    final response = await client.download(
      url,
      destination.path,
      options: Options(validateStatus: (s) => s != null && s >= 200 && s < 300),
    );
    final expected = int.tryParse(response.headers.value(Headers.contentLengthHeader) ?? '');
    if (expected != null && await destination.length() != expected) {
      throw const AppException(
        code: 'asset_download_failed',
        message: 'The filter file was incomplete. Please try again.',
      );
    }
  };
}
