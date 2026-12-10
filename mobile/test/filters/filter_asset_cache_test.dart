import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/filters/data/filter_asset_cache.dart';
import 'package:snap_filter_app/models/filter_models.dart';

import '../support/fakes.dart';

FilterAssetAccess access(String id, {String version = 'v1', String url = 'https://s/x'}) =>
    FilterAssetAccess(filterId: id, url: url, expiresIn: 3600, version: version);

void main() {
  late Directory dir;
  late List<String> downloads;
  late int sizeBytes;
  Object? failure;
  Completer<void>? gate;

  FilterAssetCache build({int maxEntries = 12, int maxBytes = 150 * 1024 * 1024}) => FilterAssetCache(
        resolveDirectory: () async => Directory('${dir.path}/filter_assets'),
        maxEntries: maxEntries,
        maxBytes: maxBytes,
        download: (url, file) async {
          downloads.add(url);
          if (gate != null) await gate!.future;
          if (failure != null) {
            // Simulate a connection dropping halfway: partial bytes written first.
            file.writeAsBytesSync(List.filled(10, 1));
            throw failure!;
          }
          file.writeAsBytesSync(List.filled(sizeBytes, 7));
        },
      );

  List<String> names() => Directory('${dir.path}/filter_assets')
      .listSync()
      .map((e) => e.path.split('/').last)
      .toList()
    ..sort();

  setUp(() {
    dir = Directory.systemTemp.createTempSync('asset_cache_test');
    downloads = [];
    sizeBytes = 100;
    failure = null;
    gate = null;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('downloads once, then serves from disk', () async {
    final cache = build();
    final a = await cache.fetch(access('f1'));
    final b = await cache.fetch(access('f1'));
    expect(a.path, b.path);
    expect(downloads, hasLength(1));
    expect(a.readAsBytesSync(), hasLength(100));
  });

  test('a new backend version re-downloads and removes the old file', () async {
    final cache = build();
    await cache.fetch(access('f1', version: 'v1'));
    await cache.fetch(access('f1', version: 'v2'));
    expect(downloads, hasLength(2));
    expect(names(), ['f1__v2']);
  });

  test('concurrent requests for the same filter share one download', () async {
    final cache = build();
    gate = Completer<void>();
    final f1 = cache.fetch(access('f1'));
    final f2 = cache.fetch(access('f1'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    gate!.complete();
    await Future.wait([f1, f2]);
    expect(downloads, hasLength(1));
  });

  test('a dropped connection leaves no partial file and nothing cached', () async {
    final cache = build();
    failure = const AppException.network();
    await expectLater(cache.fetch(access('f1')), throwsA(isA<AppException>()));
    expect(names(), isEmpty, reason: 'no .part file and no half-written asset');

    failure = null;
    final file = await cache.fetch(access('f1'));
    expect(file.existsSync(), isTrue);
  });

  test('an empty download is treated as a failure', () async {
    final cache = build();
    sizeBytes = 0;
    await expectLater(cache.fetch(access('f1')), throwsA(isA<AppException>()));
    expect(names(), isEmpty);
  });

  test('Dio connection errors surface as network errors, timeouts as timeouts', () async {
    final cache = build();
    failure = DioException(requestOptions: RequestOptions(), type: DioExceptionType.connectionError);
    await expectLater(
      cache.fetch(access('f1')),
      throwsA(isA<AppException>().having((e) => e.isNetworkProblem, 'network', isTrue)),
    );
    failure = DioException(requestOptions: RequestOptions(), type: DioExceptionType.receiveTimeout);
    await expectLater(
      cache.fetch(access('f2')),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'timeout')),
    );
  });

  test('keeps at most maxEntries files, evicting the least recently used', () async {
    final cache = build(maxEntries: 3);
    for (final id in ['a', 'b', 'c']) {
      final f = await cache.fetch(access(id));
      f.setLastModifiedSync(DateTime(2026, 1, 1, 0, 0, id.codeUnitAt(0) - 96));
    }
    await cache.fetch(access('a')); // touch a: now most recently used
    await cache.fetch(access('d'));
    expect(names(), ['a__v1', 'c__v1', 'd__v1'], reason: 'b was least recently used');
  });

  test('stays under the byte budget but never evicts the file just fetched', () async {
    final cache = build(maxBytes: 250);
    sizeBytes = 100;
    for (final id in ['a', 'b', 'c']) {
      await cache.fetch(access(id));
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    final total = Directory('${dir.path}/filter_assets').listSync().whereType<File>().fold<int>(0, (s, f) => s + f.lengthSync());
    expect(total, lessThanOrEqualTo(250));
    expect(names(), contains('c__v1'));
  });

  test('a file larger than the whole budget is still returned', () async {
    final cache = build(maxBytes: 50);
    final f = await cache.fetch(access('big'));
    expect(f.existsSync(), isTrue);
  });

  test('filter ids with unusual characters cannot escape the cache directory', () async {
    final cache = build();
    final f = await cache.fetch(access('../../evil', version: 'v/1'));
    expect(f.path.startsWith('${dir.path}/filter_assets/'), isTrue);
    expect(f.parent.path, '${dir.path}/filter_assets');
  });

  downloadTests();

  test('clear removes everything', () async {
    final cache = build();
    await cache.fetch(access('f1'));
    await cache.clear();
    expect(Directory('${dir.path}/filter_assets').existsSync(), isFalse);
  });
}

void downloadTests() {
  group('dioAssetDownload', () {
    late Directory dir;
    late FakeAdapter adapter;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('dl_test');
      adapter = FakeAdapter((_) => ResponseBody.fromBytes(List.filled(64, 5), 200));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    AssetDownload build() => dioAssetDownload(dio: Dio()..httpClientAdapter = adapter);

    test('writes the body to the destination and sends no Authorization header', () async {
      final file = File('${dir.path}/a.part');
      await build()('https://storage/x?token=1', file);
      expect(file.lengthSync(), 64);
      expect(adapter.requests.single.headers.containsKey('Authorization'), isFalse);
    });

    test('a non-2xx response fails and the caller sees an error', () async {
      adapter.handler = (_) => ResponseBody.fromBytes(const [], 403);
      await expectLater(build()('https://storage/x', File('${dir.path}/b.part')), throwsA(isA<DioException>()));
    });

    test('a body shorter than Content-Length is rejected as incomplete', () async {
      adapter.handler = (_) => ResponseBody.fromBytes(List.filled(10, 1), 200, headers: {
            Headers.contentLengthHeader: ['64'],
          });
      await expectLater(
        build()('https://storage/x', File('${dir.path}/c.part')),
        throwsA(isA<Exception>()),
      );
    });
  });
}
