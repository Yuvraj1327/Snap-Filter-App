import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/core/network/api_client.dart';
import 'package:snap_filter_app/features/filters/data/filter_repository.dart';

import '../support/fakes.dart';

Map<String, dynamic> categoryJson(String id, String name, {int order = 0}) =>
    {'id': id, 'name': name, 'description': null, 'sort_order': order, 'filter_count': 1};

Map<String, dynamic> filterJson(String id, {String category = 'c1', String? thumb = 'https://s/t.png'}) => {
      'id': id,
      'name': 'Filter $id',
      'description': null,
      'category_id': category,
      'category_name': 'Cat',
      'thumbnail_url': thumb,
      'sort_order': 0,
      'updated_at': '2026-12-01T10:00:00Z',
    };

Map<String, dynamic> page(List<Map<String, dynamic>> items, {int? total, int pageNo = 1}) =>
    {'items': items, 'total': total ?? items.length, 'page': pageNo, 'page_size': 100};

void main() {
  late FakeAdapter adapter;
  late DateTime now;
  late FilterRepository repo;

  setUp(() {
    now = DateTime(2026, 12, 10, 12);
    adapter = FakeAdapter((_) => jsonResponse(200, page(const [])));
    final api = ApiClient(
      config: testConfig,
      tokens: FakeAuthRepository(hasSession: true),
      onSessionExpired: () {},
      dio: Dio()..httpClientAdapter = adapter,
    );
    repo = FilterRepository(api, clock: () => now);
  });

  test('categories are sorted by sort order, then name', () async {
    adapter.handler = (_) => jsonResponse(200, page([
          categoryJson('b', 'Beauty', order: 2),
          categoryJson('c', 'Animals', order: 1),
          categoryJson('a', 'Zebra', order: 1),
        ]));
    final list = await repo.categories();
    expect(list.map((c) => c.id), ['c', 'a', 'b']);
  });

  test('requests the catalog endpoints with page size 100', () async {
    await repo.filters();
    final req = adapter.requests.single;
    expect(req.uri.path, '/api/v1/filters');
    expect(req.uri.queryParameters, {'page': '1', 'page_size': '100'});
  });

  test('passes the category id and keeps categories cached separately', () async {
    adapter.handler = (_) => jsonResponse(200, page([filterJson('f1')]));
    await repo.filters(categoryId: 'c1');
    await repo.filters();
    expect(adapter.requests.first.uri.queryParameters['category_id'], 'c1');
    expect(adapter.requests.last.uri.queryParameters.containsKey('category_id'), isFalse);
  });

  test('reads every page: 150 filters take two requests', () async {
    adapter.handler = (o) {
      final p = int.parse(o.uri.queryParameters['page']!);
      final ids = p == 1 ? List.generate(100, (i) => 'f$i') : List.generate(50, (i) => 'f${100 + i}');
      return jsonResponse(200, page([for (final id in ids) filterJson(id)], total: 150, pageNo: p));
    };
    final all = await repo.filters();
    expect(all, hasLength(150));
    expect(adapter.requests, hasLength(2));
    expect(all.map((f) => f.id).toSet(), hasLength(150), reason: 'unique ids');
  });

  test('a malformed item is skipped without failing the list or causing extra requests', () async {
    adapter.handler = (_) => jsonResponse(200, page([filterJson('ok'), {'id': 5}], total: 2));
    final all = await repo.filters();
    expect(all.map((f) => f.id), ['ok']);
    expect(adapter.requests, hasLength(1));
  });

  test('a filter without a thumbnail is still listed', () async {
    adapter.handler = (_) => jsonResponse(200, page([filterJson('f1', thumb: null)]));
    expect((await repo.filters()).single.thumbnailUrl, isNull);
  });

  test('lists are cached until the TTL, then reloaded', () async {
    adapter.handler = (_) => jsonResponse(200, page([filterJson('f1')]));
    await repo.filters();
    await repo.filters();
    expect(adapter.requests, hasLength(1));

    now = now.add(const Duration(minutes: 44));
    await repo.filters();
    expect(adapter.requests, hasLength(1));

    now = now.add(const Duration(minutes: 2)); // 46 min: signed thumbnail URLs would soon expire
    await repo.filters();
    expect(adapter.requests, hasLength(2));
  });

  test('refresh bypasses the cache and invalidate clears it', () async {
    adapter.handler = (_) => jsonResponse(200, page([filterJson('f1')]));
    await repo.filters();
    await repo.filters(refresh: true);
    expect(adapter.requests, hasLength(2));
    repo.invalidate();
    await repo.filters();
    expect(adapter.requests, hasLength(3));
  });

  test('a failed load is not cached', () async {
    adapter.handler = (_) => jsonResponse(500, errorBody('server_error', 'boom'));
    await expectLater(repo.filters(), throwsA(isA<AppException>()));
    adapter.handler = (_) => jsonResponse(200, page([filterJson('f1')]));
    expect(await repo.filters(), hasLength(1));
  });

  test('an unexpected response shape is an error, not an empty list', () async {
    adapter.handler = (_) => jsonResponse(200, {'unexpected': true});
    await expectLater(repo.filters(), throwsA(isA<AppException>()));
  });

  test('assetAccess parses the signed URL and version', () async {
    adapter.handler = (_) => jsonResponse(200, {
          'filter_id': 'f1',
          'url': 'https://storage/x?token=abc',
          'expires_in': 3600,
          'version': 'v-123',
        });
    final access = await repo.assetAccess('f1');
    expect(adapter.requests.single.uri.path, '/api/v1/filters/f1/asset');
    expect(access.version, 'v-123');
    expect(access.url, contains('token=abc'));
  });

  test('assetAccess surfaces a disabled filter as a 404', () async {
    adapter.handler = (_) => jsonResponse(404, errorBody('not_found', 'Filter not found'));
    await expectLater(
      repo.assetAccess('gone'),
      throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 404)),
    );
  });

  group('featured', () {
    test('reads the JSON array from /filters/featured and caches it', () async {
      adapter.handler = (_) => jsonResponse(200, [filterJson('a'), filterJson('b')]);
      final first = await repo.featured();
      expect(first.map((f) => f.id), ['a', 'b']);
      expect(adapter.requests.single.uri.path, '/api/v1/filters/featured');

      await repo.featured();
      expect(adapter.requests, hasLength(1), reason: 'second call served from the cache');

      await repo.featured(refresh: true);
      expect(adapter.requests, hasLength(2));
    });

    test('skips malformed items and fails on a non-array answer', () async {
      adapter.handler = (_) => jsonResponse(200, [filterJson('a'), {'id': 5}]);
      expect((await repo.featured()).map((f) => f.id), ['a']);

      repo.invalidate();
      adapter.handler = (_) => jsonResponse(200, {'items': []});
      await expectLater(repo.featured(), throwsA(isA<AppException>()));
    });

    test('an empty list is a valid answer', () async {
      adapter.handler = (_) => jsonResponse(200, <Object>[]);
      expect(await repo.featured(), isEmpty);
    });
  });
}
