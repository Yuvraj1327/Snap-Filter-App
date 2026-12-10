import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/filters/data/api_filter_asset_loader.dart';
import 'package:snap_filter_app/features/filters/data/filter_asset_cache.dart';
import 'package:snap_filter_app/models/filter_models.dart';

import '../camera/camera_fakes.dart';

class _Repo extends FakeFilterRepository {
  Object? error;
  String version = 'v1';
  int accessCalls = 0;

  @override
  Future<FilterAssetAccess> assetAccess(String filterId) async {
    accessCalls++;
    if (error != null) throw error!;
    return FilterAssetAccess(filterId: filterId, url: 'https://s/$filterId', expiresIn: 3600, version: version);
  }
}

void main() {
  late Directory dir;
  late _Repo repo;
  late List<String> downloaded;
  late ApiFilterAssetLoader loader;
  const filter = ArFilter(id: 'f1', name: 'Glasses');

  setUp(() {
    dir = Directory.systemTemp.createTempSync('loader_test');
    repo = _Repo();
    downloaded = [];
    loader = ApiFilterAssetLoader(
      repo,
      FilterAssetCache(
        resolveDirectory: () async => dir,
        download: (url, file) async {
          downloaded.add(url);
          file.writeAsBytesSync([1, 2, 3]);
        },
      ),
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('resolves a filter to a local file path', () async {
    final path = await loader.assetPathFor(filter);
    expect(File(path).existsSync(), isTrue);
    expect(downloaded, ['https://s/f1']);
  });

  test('only the requested filter is downloaded (no bulk preloading)', () async {
    await loader.assetPathFor(filter);
    expect(downloaded, hasLength(1));
  });

  test('second use hits the cache; a new version downloads again', () async {
    await loader.assetPathFor(filter);
    await loader.assetPathFor(filter);
    expect(downloaded, hasLength(1));
    repo.version = 'v2';
    await loader.assetPathFor(filter);
    expect(downloaded, hasLength(2));
  });

  test('a disabled filter (404) is not downloaded and the error propagates', () async {
    repo.error = const AppException.unknown(404);
    await expectLater(
      loader.assetPathFor(filter),
      throwsA(isA<AppException>().having((e) => e.statusCode, 'status', 404)),
    );
    expect(downloaded, isEmpty);
  });
}
