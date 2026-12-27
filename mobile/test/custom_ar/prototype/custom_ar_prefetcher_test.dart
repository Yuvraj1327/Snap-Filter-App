import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_model_store.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_prefetcher.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/models/filter_models.dart';

List<int> _bytes(int seed, int n) => List.generate(n, (i) => (i * 7 + seed) & 0xff);

CustomArFilterSpec _spec(String id, List<int> data) => CustomArFilterSpec(
      modelId: id,
      name: id,
      kind: ArFitKind.hair,
      origin: CustomArOrigin.remote,
      summaryId: id,
      sha256: crypto.sha256.convert(data).toString(),
      model: CustomModelInfo(sha256: crypto.sha256.convert(data).toString(), bytes: data.length, fit: const {'kind': 'hair'}),
    );

/// The automatic background saving of 3D models that replaces the manual "download 3D filters" step.
void main() {
  late Directory dir;
  late Map<String, List<int>> served;
  late List<String> downloads;
  late bool allowed;
  late int stored;
  Object? downloadFailure;
  late CustomArModelStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('prefetch_test');
    served = {};
    downloads = [];
    allowed = true;
    stored = 0;
    downloadFailure = null;
    store = CustomArModelStore(
      resolveDirectory: () async => Directory('${dir.path}/models'),
      access: (id) async => FilterAssetAccess(filterId: id, url: 'https://storage/$id', expiresIn: 3600, version: 'v'),
      download: (url, file) async {
        downloads.add(url.split('/').last);
        if (downloadFailure != null) throw downloadFailure!;
        file.writeAsBytesSync(served[url.split('/').last]!);
        allowed = allowed; // (the real one may flip while downloading; tests flip it from outside)
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  CustomArPrefetcher prefetcher({int budget = 120 * 1024 * 1024}) => CustomArPrefetcher(store: store, canRun: () => allowed, onStored: () => stored++, budgetBytes: budget);

  test('saves every model that is missing, one at a time, and skips what is already on the device', () async {
    final a = _bytes(1, 3000), b = _bytes(2, 3000), c = _bytes(3, 3000);
    served = {'a': a, 'b': b, 'c': c};
    await store.ensure(_spec('b', b)); // already there
    downloads.clear();
    final n = await prefetcher().run([_spec('a', a), _spec('b', b), _spec('c', c)]);
    expect(n, 2);
    expect(downloads, ['a', 'c']);
    expect(stored, 2);
    expect(await store.isCached(_spec('a', a)), isTrue);
  });

  test('it never starts without a verified, unmetered connection (mobile data / offline / signed out)', () async {
    final a = _bytes(1, 3000);
    served = {'a': a};
    allowed = false;
    expect(await prefetcher().run([_spec('a', a)]), 0);
    expect(downloads, isEmpty);
  });

  test('it stops the moment the connection goes away', () async {
    final a = _bytes(1, 3000), b = _bytes(2, 3000);
    served = {'a': a, 'b': b};
    final p = CustomArPrefetcher(store: store, canRun: () => downloads.isEmpty, onStored: () => stored++);
    expect(await p.run([_spec('a', a), _spec('b', b)]), 1, reason: 'the second check found the connection gone');
    expect(downloads, ['a']);
  });

  test('an offline failure ends the pass; any other failure skips that one model and carries on, without retry loops', () async {
    final a = _bytes(1, 3000), b = _bytes(2, 3000);
    served = {'a': a, 'b': b};
    downloadFailure = DioException(requestOptions: RequestOptions(), type: DioExceptionType.connectionError);
    expect(await prefetcher().run([_spec('a', a), _spec('b', b)]), 0);
    expect(downloads, ['a'], reason: 'offline: no point trying the next one');
    downloadFailure = DioException(requestOptions: RequestOptions(), type: DioExceptionType.badResponse);
    downloads.clear();
    final p = prefetcher();
    expect(await p.run([_spec('a', a), _spec('b', b)]), 0);
    expect(downloads, ['a', 'b']);
    downloads.clear();
    expect(await p.run([_spec('a', a), _spec('b', b)]), 0);
    expect(downloads, isEmpty, reason: 'a model that failed is not retried in the same session');
  });

  test('it keeps within its storage budget', () async {
    final a = _bytes(1, 3000), b = _bytes(2, 3000), c = _bytes(3, 1000);
    served = {'a': a, 'b': b, 'c': c};
    final n = await prefetcher(budget: 4500).run([_spec('a', a), _spec('b', b), _spec('c', c)]);
    expect(n, 2, reason: 'a (3000) fits, b (3000) would pass 4500, the smaller c (1000) still fits');
    expect(downloads, ['a', 'c']);
  });

  test('bundled models are never "downloaded"', () async {
    expect(await prefetcher().run([CustomArCatalog.classicShort]), 0);
    expect(downloads, isEmpty);
  });

  test('two overlapping passes do not download twice', () async {
    final a = _bytes(1, 3000);
    served = {'a': a};
    final p = prefetcher();
    final results = await Future.wait([p.run([_spec('a', a)]), p.run([_spec('a', a)])]);
    expect(results.reduce((x, y) => x + y), 1);
    expect(downloads, ['a']);
  });
}
