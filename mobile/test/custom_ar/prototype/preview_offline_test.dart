import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_catalog_cache.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/filters/data/preview_image_store.dart';
import 'package:snap_filter_app/models/filter_models.dart';

class _Net implements HttpClientAdapter {
  _Net(this.online);

  bool online;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests++;
    if (!online) throw const SocketException('offline');
    return ResponseBody.fromBytes([7, 7, 7], 200);
  }

  @override
  void close({bool force = false}) {}
}

/// Offline: the list of downloaded filters is remembered with the stable key of each preview, and the preview picture that was
/// downloaded while online is found on disk without any network.
void main() {
  const signed = 'https://x.supabase.co/storage/v1/object/sign/filter-previews/id1/thumbnail-ab12.webp?token=SECRET';

  CustomArFilterSpec remote() => CustomArFilterSpec.fromSummary(FilterSummary.fromJson({
        'id': 'id1',
        'name': 'Pompadour',
        'description': null,
        'category_id': 'c',
        'category_name': 'Hairstyles',
        'thumbnail_url': signed,
        'sort_order': 0,
        'updated_at': null,
        'provider': 'custom_3d',
        'kind': 'hair',
        'model': {
          'sha256': 'd' * 64,
          'bytes': 5000,
          'triangles': 20000,
          'fit': {'kind': 'hair', 'offsetCm': [0.0, 2.7, -4.2]},
        },
      }))!;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the remembered list keeps the preview key but never the signature token', () async {
    final cache = SharedPreferencesCustomArCatalogCache();
    await cache.write([remote()]);
    final raw = (await SharedPreferences.getInstance()).getString(SharedPreferencesCustomArCatalogCache.key)!;
    expect(raw, isNot(contains('SECRET')));
    final back = (await cache.read()).single;
    expect(back.thumbnailUrl, 'https://x.supabase.co/storage/v1/object/sign/filter-previews/id1/thumbnail-ab12.webp');
    expect(previewCacheKey(back.thumbnailUrl!), previewCacheKey(signed));
  });

  test('a preview downloaded online still shows offline after a restart, from the remembered list', () async {
    final dir = await Directory.systemTemp.createTemp('offline_previews');
    addTearDown(() => dir.deleteSync(recursive: true));
    final net = _Net(true);
    DiskPreviewImageStore store() => DiskPreviewImageStore(directory: () async => dir, dio: Dio()..httpClientAdapter = net);

    final cache = SharedPreferencesCustomArCatalogCache();
    await cache.write([remote()]);
    expect(await store().resolve(signed), isNotNull); // online: downloaded once
    expect(net.requests, 1);

    net
      ..online = false
      ..requests = 0;
    final offlineSpec = (await cache.read()).single; // the list from the remembered copy: no token
    final file = await store().resolve(offlineSpec.thumbnailUrl!);
    expect(file, isNotNull);
    expect(file!.readAsBytesSync(), [7, 7, 7]);
    expect(net.requests, 0, reason: 'no network needed');
  });

  test('a preview that was never downloaded gives a placeholder offline (null), not an error', () async {
    final dir = await Directory.systemTemp.createTemp('offline_previews2');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = DiskPreviewImageStore(directory: () async => dir, dio: Dio()..httpClientAdapter = _Net(false));
    expect(await store.resolve('https://x.supabase.co/storage/v1/object/sign/filter-previews/id2/thumbnail-cd34.webp'), isNull);
  });
}
