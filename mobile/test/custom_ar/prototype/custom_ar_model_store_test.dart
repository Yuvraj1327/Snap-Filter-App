import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_model_store.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/models/filter_models.dart';

List<int> bytesOf(int seed, [int n = 4096]) => List.generate(n, (i) => (i * 7 + seed) & 0xff);

CustomArFilterSpec specFor(String id, List<int> data) => CustomArFilterSpec(
      modelId: id,
      name: id,
      kind: ArFitKind.hair,
      origin: CustomArOrigin.remote,
      summaryId: id,
      sha256: crypto.sha256.convert(data).toString(),
      model: CustomModelInfo(sha256: crypto.sha256.convert(data).toString(), bytes: data.length, fit: const {'kind': 'hair'}),
    );

void main() {
  late Directory dir;
  late int accessCalls;
  late List<String> downloads;
  late Map<String, List<int>> served;
  Object? accessFailure;
  Object? downloadFailure;
  Completer<void>? gate;

  CustomArModelStore build({int maxBytes = 400 * 1024 * 1024}) => CustomArModelStore(
        resolveDirectory: () async => Directory('${dir.path}/custom_ar_models'),
        maxBytes: maxBytes,
        access: (id) async {
          accessCalls++;
          if (accessFailure != null) throw accessFailure!;
          return FilterAssetAccess(filterId: id, url: 'https://storage/$id', expiresIn: 3600, version: 'v');
        },
        download: (url, file) async {
          downloads.add(url);
          if (gate != null) await gate!.future;
          if (downloadFailure != null) {
            file.writeAsBytesSync([1, 2, 3]); // a connection dropping halfway leaves partial bytes
            throw downloadFailure!;
          }
          file.writeAsBytesSync(served[url.split('/').last]!);
        },
      );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('custom_ar_store_test');
    accessCalls = 0;
    downloads = [];
    served = {};
    accessFailure = null;
    downloadFailure = null;
    gate = null;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<CustomArModelException> failureOf(Future<Object?> f) async {
    try {
      await f;
    } on CustomArModelException catch (e) {
      return e;
    }
    fail('expected a CustomArModelException');
  }

  List<String> files() =>
      Directory('${dir.path}/custom_ar_models').existsSync()
          ? (Directory('${dir.path}/custom_ar_models').listSync(recursive: true).whereType<File>().map((f) => f.path.split('custom_ar_models/').last).toList()..sort())
          : [];

  test('downloads a model once, verifies it, and later uses never touch the network (offline works)', () async {
    final data = bytesOf(1);
    served['m1'] = data;
    final store = build();
    final spec = specFor('m1', data);
    final a = await store.ensure(spec);
    expect(a.readAsBytesSync(), data);
    expect(downloads, ['https://storage/m1']);
    expect(await store.isCached(spec), isTrue);

    accessFailure = const AppException.network(); // offline now
    final b = await build().ensure(spec); // even a brand-new store (app restart) finds it on disk
    expect(b.path, a.path);
    expect(accessCalls, 1, reason: 'no signed URL was even requested the second time');
    expect(downloads, hasLength(1));
  });

  test('a corrupt download (wrong hash) is rejected, deleted and never becomes a usable model', () async {
    final good = bytesOf(1);
    served['m1'] = bytesOf(2); // same size, different content
    final spec = specFor('m1', good);
    final e = await failureOf(build().ensure(spec));
    expect(e.code, 'corrupt');
    expect(files(), isEmpty, reason: 'no .part or model left behind');
    expect(await build().isCached(spec), isFalse);
  });

  test('a truncated download (wrong size) is rejected', () async {
    final good = bytesOf(1);
    served['m1'] = good.sublist(0, 100);
    expect((await failureOf(build().ensure(specFor('m1', good)))).code, 'corrupt');
    expect(files(), isEmpty);
  });

  test('a connection that drops halfway leaves nothing behind, and the next try downloads cleanly', () async {
    final data = bytesOf(3);
    served['m1'] = data;
    downloadFailure = DioException(requestOptions: RequestOptions(), type: DioExceptionType.connectionError);
    final store = build();
    final spec = specFor('m1', data);
    expect((await failureOf(store.ensure(spec))).code, 'offline');
    expect(files(), isEmpty);
    downloadFailure = null;
    expect((await store.ensure(spec)).readAsBytesSync(), data);
    expect(files(), hasLength(1));
  });

  test('error mapping: offline, withdrawn (404) and a server refusal are told apart', () async {
    final spec = specFor('m1', bytesOf(1));
    accessFailure = const AppException.network();
    expect((await failureOf(build().ensure(spec))).code, 'offline');
    accessFailure = const AppException(code: 'not_found', message: 'x', statusCode: 404);
    expect((await failureOf(build().ensure(spec))).code, 'no_access');
    accessFailure = const AppException(code: 'server_error', message: 'x', statusCode: 500);
    expect((await failureOf(build().ensure(spec))).code, 'download_failed');
  });

  test('a cached file that was damaged on disk is detected and fetched again', () async {
    final data = bytesOf(4);
    served['m1'] = data;
    final store = build();
    final spec = specFor('m1', data);
    final f = await store.ensure(spec);
    f.writeAsBytesSync(bytesOf(9)); // same size, different bytes (disk damage)
    final fresh = build(); // a new run: the "hashed once" memory is gone
    expect(await fresh.isCached(spec), isFalse);
    expect((await fresh.ensure(spec)).readAsBytesSync(), data);
    expect(downloads, hasLength(2));
  });

  test('two requests for the same model share one download', () async {
    final data = bytesOf(5);
    served['m1'] = data;
    gate = Completer<void>();
    final store = build();
    final spec = specFor('m1', data);
    final a = store.ensure(spec);
    final b = store.ensure(spec);
    await pumpEventQueue();
    gate!.complete();
    expect((await a).path, (await b).path);
    expect(downloads, hasLength(1));
  });

  test('a new version of a model (new hash) replaces the old file', () async {
    final v1 = bytesOf(6);
    final v2 = bytesOf(7);
    served['m1'] = v1;
    final store = build();
    await store.ensure(specFor('m1', v1));
    served['m1'] = v2;
    final f2 = await store.ensure(specFor('m1', v2));
    expect(f2.readAsBytesSync(), v2);
    expect(files(), hasLength(1), reason: 'only the current version is kept');
  });

  test('bundled models have nothing to download', () async {
    expect((await failureOf(build().ensure(CustomArCatalog.classicShort))).code, 'not_downloadable');
  });

  test('clear removes every downloaded model (and half-finished downloads) and reports sizes before', () async {
    final store = build();
    for (final id in ['m1', 'm2']) {
      served[id] = bytesOf(id.hashCode & 0xff);
      await store.ensure(specFor(id, served[id]!));
    }
    expect(await store.count(), 2);
    expect(await store.sizeBytes(), 2 * 4096);
    await store.clear();
    expect(await store.count(), 0);
    expect(await store.sizeBytes(), 0);
    expect(files(), isEmpty);
    await store.clear(); // idempotent
  });

  test('clearing does not touch anything outside the model folder (user data stays)', () async {
    final photos = File('${dir.path}/photos/me.jpg')..createSync(recursive: true);
    photos.writeAsBytesSync([1, 2, 3]);
    final store = build();
    served['m1'] = bytesOf(1);
    await store.ensure(specFor('m1', served['m1']!));
    await store.clear();
    expect(photos.existsSync(), isTrue);
  });

  test('past the size limit the least recently used model is evicted, never the one just downloaded', () async {
    final store = build(maxBytes: 9000); // room for two 4096-byte models
    for (final id in ['m1', 'm2', 'm3']) {
      served[id] = bytesOf(id.codeUnitAt(1));
      await store.ensure(specFor(id, served[id]!));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(files().any((f) => f.startsWith('m3/')), isTrue);
    expect(files().any((f) => f.startsWith('m1/')), isFalse, reason: 'the oldest went');
    expect(await store.count(), 2);
  });
}
