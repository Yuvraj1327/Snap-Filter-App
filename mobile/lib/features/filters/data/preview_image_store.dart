import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../../../utils/app_logger.dart';

/// The stable identity of a preview picture. Previews are served as short-lived signed URLs, so the query (the token) is dropped:
/// the same stored picture always has the same key, and a replaced picture (the server names it differently) gets a new one.
String previewCacheKey(String url) => sha1.convert(previewUrlWithoutToken(url).codeUnits).toString();

/// [url] without its query and fragment (the signature): what stays the same between two signed links to one stored picture.
String previewUrlWithoutToken(String url) {
  final cut = url.indexOf(RegExp(r'[?#]'));
  return cut < 0 ? url : url.substring(0, cut);
}

/// Keeps the human preview pictures of the 3D filters on the device: each picture is downloaded once, then read from disk, so
/// scrolling the camera carousel or opening Explore again (also offline) never downloads it again.
abstract interface class PreviewImageStore {
  /// The picture if it is already on the device (no I/O after the first call), else null.
  File? cached(String url);

  /// The picture's file: from disk, or downloaded once. Null when there is no connection or the picture is gone: callers show a
  /// placeholder, nothing throws.
  Future<File?> resolve(String url);

  Future<void> clear();
}

class DiskPreviewImageStore implements PreviewImageStore {
  DiskPreviewImageStore({Future<Directory> Function()? directory, Dio? dio, this.maxFiles = 400, this.maxBytes = 2 * 1024 * 1024})
      : _directory = directory ?? _defaultDirectory,
        _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 20)));

  final Future<Directory> Function() _directory;
  final Dio _dio;

  /// Oldest pictures are removed beyond this many (a picture is a few KB; this is a safety net, not a quota users meet).
  final int maxFiles;
  final int maxBytes;

  final Map<String, File> _known = {};
  final Map<String, Future<File?>> _inFlight = {};

  static Future<Directory> _defaultDirectory() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}${Platform.pathSeparator}filter_previews');
  }

  @override
  File? cached(String url) => _known[previewCacheKey(url)];

  @override
  Future<File?> resolve(String url) {
    final key = previewCacheKey(url);
    final known = _known[key];
    if (known != null && known.existsSync()) return Future.value(known);
    return _inFlight[key] ??= _load(url, key).whenComplete(() {
      _inFlight.remove(key); // (a block: returning the removed future would make it wait for itself)
    });
  }

  Future<File?> _load(String url, String key) async {
    try {
      final dir = await _directory();
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}$key.webp');
      if (file.existsSync() && file.lengthSync() > 0) {
        return _known[key] = file;
      }
      final response = await _dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty || bytes.length > maxBytes) return null;
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path); // atomic: a half-written picture is never read
      unawaited(_prune(dir));
      return _known[key] = file;
    } on Object catch (e) {
      // Offline, expired link, deleted picture, no storage plugin (tests): the placeholder is shown instead.
      AppLogger.info('Preview picture unavailable: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _prune(Directory dir) async {
    try {
      final files = [for (final e in dir.listSync()) if (e is File && e.path.endsWith('.webp')) e];
      if (files.length <= maxFiles) return;
      files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      for (final f in files.take(files.length - maxFiles)) {
        f.deleteSync();
        _known.removeWhere((_, v) => v.path == f.path);
      }
    } on Object catch (e) {
      AppLogger.info('Preview cache pruning failed: ${e.runtimeType}');
    }
  }

  @override
  Future<void> clear() async {
    _known.clear();
    try {
      final dir = await _directory();
      if (dir.existsSync()) await dir.delete(recursive: true);
    } on Object catch (e) {
      AppLogger.info('Preview cache could not be cleared: ${e.runtimeType}');
    }
  }
}

/// Test double: serves nothing (so widgets fall back to their placeholder) or whatever [files] maps. Like the disk store, a picture
/// is only "already on the device" ([cached]) after it was [resolve]d once.
class InMemoryPreviewImageStore implements PreviewImageStore {
  InMemoryPreviewImageStore([Map<String, File>? files]) : files = files ?? {};

  final Map<String, File> files;
  final List<String> requested = [];
  final Set<String> _seen = {};

  @override
  File? cached(String url) => _seen.contains(previewCacheKey(url)) ? files[previewCacheKey(url)] : null;

  @override
  Future<File?> resolve(String url) async {
    requested.add(url);
    final key = previewCacheKey(url);
    final file = files[key];
    if (file != null) _seen.add(key);
    return file;
  }

  @override
  Future<void> clear() async => files.clear();
}
