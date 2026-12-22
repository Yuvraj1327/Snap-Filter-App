import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../../core/errors/app_exception.dart';
import '../../../../models/filter_models.dart';
import '../../../../utils/app_logger.dart';
import '../domain/custom_ar_catalog.dart';

/// Why a model could not be made available. The codes are stable (tests and the camera map them to messages).
class CustomArModelException implements Exception {
  const CustomArModelException(this.code, [this.detail]);

  /// `offline` (no connection and not cached), `no_access` (the filter was withdrawn), `download_failed`, `corrupt` (size or hash
  /// does not match what the catalogue promised), `not_downloadable` (a bundled model has nothing to download).
  final String code;
  final String? detail;

  @override
  String toString() => 'CustomArModelException($code${detail == null ? '' : ': $detail'})';
}

/// Downloads [url] into [destination]; throws on any failure (same contract as the 2D filter cache).
typedef ModelDownload = Future<void> Function(String url, File destination);

/// Disk store for downloaded 3D models: each one is downloaded **once** per version, verified against the size and SHA-256 the
/// backend measured, and then used offline for ever (no network call at all while the cached file verifies).
///
/// * Layout: `<dir>/<filterId>/<sha256>.glb`. A new version has a new hash, so the old file is removed after the new one is in.
/// * Atomic: the download goes to a `.part` file that is renamed only after size and hash match. A dropped connection, a killed
///   app or a tampered response can never leave a usable-looking corrupt model behind.
/// * Self-healing: a cached file that no longer verifies (disk damage, partial write) is deleted and fetched again.
/// * Concurrent requests for the same model share one download.
/// * It holds models only. Cleaning it never touches user data (photos, account, settings, favourites).
class CustomArModelStore {
  CustomArModelStore({
    required this.resolveDirectory,
    required this.access,
    required this.download,
    this.maxBytes = 400 * 1024 * 1024,
  });

  final Future<Directory> Function() resolveDirectory;

  /// Short-lived signed URL of a filter's model (`GET /filters/{id}/asset`).
  final Future<FilterAssetAccess> Function(String filterId) access;
  final ModelDownload download;

  /// Least recently used models are evicted past this size (a model in use is never evicted).
  final int maxBytes;

  final _inFlight = <String, Future<File>>{};
  final _verified = <String>{};

  /// The local file of [spec], downloading it first when it is not stored (or no longer verifies).
  Future<File> ensure(CustomArFilterSpec spec) async {
    final info = spec.model;
    final id = spec.summaryId;
    if (spec.isBundled || info == null || id == null) throw const CustomArModelException('not_downloadable');
    return await _inFlight.putIfAbsent(id + info.sha256, () async {
      try {
        return await _ensure(id, info);
      } finally {
        unawaited(_inFlight.remove(id + info.sha256));
      }
    });
  }

  /// Whether the model is stored and still matches (no network involved). Used to offer filters while offline.
  Future<bool> isCached(CustomArFilterSpec spec) async {
    final info = spec.model;
    final id = spec.summaryId;
    if (info == null || id == null) return false;
    return _verify(await _file(id, info), info);
  }

  Future<File> _file(String filterId, CustomModelInfo info) async {
    final dir = await resolveDirectory();
    return File(p.join(dir.path, _safe(filterId), '${info.sha256}.glb'));
  }

  Future<File> _ensure(String filterId, CustomModelInfo info) async {
    final target = await _file(filterId, info);
    if (await _verify(target, info)) {
      await target.setLastModified(DateTime.now()); // recently used
      return target;
    }
    if (await target.exists()) await _quietDelete(target); // present but damaged: fetch it again

    final fileAccess = await _access(filterId);
    await target.parent.create(recursive: true);
    final partial = File('${target.path}.part');
    try {
      if (await partial.exists()) await partial.delete();
      await download(fileAccess.url, partial);
      if (!await partial.exists()) throw const CustomArModelException('download_failed', 'no file');
      if (await partial.length() != info.bytes) throw CustomArModelException('corrupt', 'size ${await partial.length()} != ${info.bytes}');
      if (await _sha256(partial) != info.sha256) throw const CustomArModelException('corrupt', 'hash mismatch');
      await partial.rename(target.path);
    } on CustomArModelException {
      await _quietDelete(partial);
      rethrow;
    } on DioException catch (e) {
      await _quietDelete(partial);
      AppLogger.error('3D model download failed', e);
      final offline = e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout;
      throw CustomArModelException(offline ? 'offline' : 'download_failed');
    } on Object catch (e) {
      await _quietDelete(partial);
      AppLogger.error('3D model download failed', e);
      throw const CustomArModelException('download_failed');
    }
    _verified.add(target.path);
    await _removeOtherVersions(target);
    await _evict(keep: target);
    return target;
  }

  Future<FilterAssetAccess> _access(String filterId) async {
    try {
      return await access(filterId);
    } on AppException catch (e) {
      // 404 = unpublished / deleted since the list was read; a network problem = offline; anything else = the server refused.
      if (e.statusCode == 404) throw const CustomArModelException('no_access');
      throw CustomArModelException(e.isNetworkProblem ? 'offline' : 'download_failed');
    } on DioException catch (e) {
      throw CustomArModelException(e.type == DioExceptionType.badResponse ? 'no_access' : 'offline');
    } on Object catch (e) {
      AppLogger.error('Could not get access to a 3D model', e);
      throw const CustomArModelException('download_failed');
    }
  }

  Future<bool> _verify(File file, CustomModelInfo info) async {
    if (!await file.exists()) return false;
    if (await file.length() != info.bytes) return false;
    if (_verified.contains(file.path)) return true; // hashed once per run; size is re-checked every time
    final ok = await _sha256(file) == info.sha256;
    if (ok) _verified.add(file.path);
    return ok;
  }

  static Future<String> _sha256(File f) async => (await crypto.sha256.bind(f.openRead()).first).toString();

  static String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9\-]'), '-');

  /// Total size of every stored model.
  Future<int> sizeBytes() async {
    final dir = await resolveDirectory();
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final e in dir.list(recursive: true)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  /// Number of stored models (finished files only).
  Future<int> count() async {
    final dir = await resolveDirectory();
    if (!await dir.exists()) return 0;
    var n = 0;
    await for (final e in dir.list(recursive: true)) {
      if (e is File && e.path.endsWith('.glb')) n++;
    }
    return n;
  }

  /// Removes every downloaded model and any half-finished download. Nothing else (no photos, account data or settings).
  Future<void> clear() async {
    final dir = await resolveDirectory();
    _verified.clear();
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<void> _removeOtherVersions(File keep) async {
    await for (final e in keep.parent.list()) {
      if (e is File && e.path != keep.path && !e.path.endsWith('.part')) await _quietDelete(e);
    }
  }

  Future<void> _evict({required File keep}) async {
    final dir = await resolveDirectory();
    final files = <({File file, DateTime used, int size})>[];
    await for (final e in dir.list(recursive: true)) {
      if (e is File && e.path.endsWith('.glb')) {
        final st = await e.stat();
        files.add((file: e, used: st.modified, size: st.size));
      }
    }
    files.sort((a, b) => a.used.compareTo(b.used));
    var total = files.fold<int>(0, (s, f) => s + f.size);
    for (final f in files) {
      if (total <= maxBytes) break;
      if (f.file.path == keep.path) continue;
      await _quietDelete(f.file);
      total -= f.size;
    }
  }

  Future<void> _quietDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on Object catch (e) {
      AppLogger.error('Could not delete a cached model', e);
    }
  }
}

/// [ModelDownload] over HTTP with a dedicated Dio: signed storage URLs must never receive the user's bearer token.
ModelDownload dioModelDownload({Dio? dio}) {
  final client = dio ??
      Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 60),
      ));
  return (url, destination) async {
    await client.download(
      url,
      destination.path,
      options: Options(validateStatus: (s) => s != null && s >= 200 && s < 300),
    );
  };
}
