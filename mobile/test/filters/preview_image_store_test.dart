import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/filters/data/preview_image_store.dart';

/// Answers every request from [handler] and counts them: the store is checked without a network.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  Future<ResponseBody> Function(RequestOptions) handler;
  final List<String> urls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    urls.add(options.uri.toString());
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _ok(List<int> bytes) => ResponseBody.fromBytes(bytes, 200, headers: {Headers.contentTypeHeader: ['image/webp']});

void main() {
  late Directory dir;
  late _Adapter net;

  DiskPreviewImageStore store({int maxFiles = 400}) => DiskPreviewImageStore(
        directory: () async => dir,
        dio: Dio()..httpClientAdapter = net,
        maxFiles: maxFiles,
      );

  const signed1 = 'https://x.supabase.co/storage/v1/object/sign/filter-previews/f1/thumbnail-aa11.webp?token=AAA';
  const signed2 = 'https://x.supabase.co/storage/v1/object/sign/filter-previews/f1/thumbnail-aa11.webp?token=BBB';
  const replaced = 'https://x.supabase.co/storage/v1/object/sign/filter-previews/f1/thumbnail-bb22.webp?token=CCC';

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('previews');
    net = _Adapter((_) async => _ok([1, 2, 3, 4]));
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  test('the cache key ignores the signature but follows the stored picture', () {
    expect(previewCacheKey(signed1), previewCacheKey(signed2));
    expect(previewCacheKey(signed1), isNot(previewCacheKey(replaced)));
    expect(previewUrlWithoutToken(signed1), 'https://x.supabase.co/storage/v1/object/sign/filter-previews/f1/thumbnail-aa11.webp');
  });

  test('a picture is downloaded once; the same picture under a new signed link is read from disk', () async {
    final s = store();
    final a = await s.resolve(signed1);
    final b = await s.resolve(signed2);
    expect(a!.readAsBytesSync(), [1, 2, 3, 4]);
    expect(b!.path, a.path);
    expect(net.urls, [signed1], reason: 'no second download');
    expect(s.cached(signed2), isNotNull, reason: 'known without any I/O afterwards');
  });

  test('a new app start still finds it on disk: previously downloaded previews work offline', () async {
    await store().resolve(signed1);
    net.urls.clear();
    net.handler = (_) async => throw const SocketException('offline');
    final fresh = store(); // a new process: nothing in memory
    final file = await fresh.resolve(signed2);
    expect(file, isNotNull);
    expect(file!.readAsBytesSync(), [1, 2, 3, 4]);
    expect(net.urls, isEmpty, reason: 'served from disk, the network was never asked');
  });

  test('offline and never downloaded: null (a placeholder), never an exception', () async {
    net.handler = (_) async => throw const SocketException('offline');
    expect(await store().resolve(signed1), isNull);
  });

  test('an expired link or a deleted picture (HTTP error) gives null and leaves nothing half-written', () async {
    net.handler = (_) async => ResponseBody.fromString('nope', 400);
    expect(await store().resolve(signed1), isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('empty and oversized answers are not kept', () async {
    net.handler = (_) async => _ok(const []);
    expect(await store().resolve(signed1), isNull);
    net.handler = (_) async => _ok(List.filled(3 * 1024 * 1024, 7));
    expect(await store().resolve(signed1), isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('two requests at once share one download', () async {
    final s = store();
    final both = await Future.wait([s.resolve(signed1), s.resolve(signed2)]);
    expect(both[0]!.path, both[1]!.path);
    expect(net.urls, hasLength(1));
  });

  test('a replaced picture (new stored name) is downloaded again', () async {
    final s = store();
    await s.resolve(signed1);
    net.handler = (_) async => _ok([9, 9]);
    final next = await s.resolve(replaced);
    expect(next!.readAsBytesSync(), [9, 9]);
  });

  test('the oldest pictures are removed beyond the limit; clear() removes everything', () async {
    final s = store(maxFiles: 2);
    for (final n in ['a', 'b', 'c']) {
      await s.resolve('https://x/y/$n.webp?token=1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(dir.listSync().where((e) => e.path.endsWith('.webp')), hasLength(2));
    await s.clear();
    expect(dir.existsSync(), isFalse);
    expect(s.cached('https://x/y/c.webp?token=1'), isNull);
  });
}
