import '../../camera/data/filter_asset_loader.dart';
import '../../camera/domain/ar_models.dart';
import 'filter_asset_cache.dart';
import 'filter_repository.dart';

/// [FilterAssetLoader] backed by the FastAPI asset endpoint and the disk cache.
/// Only the requested filter is fetched: assets are never preloaded in bulk.
class ApiFilterAssetLoader implements FilterAssetLoader {
  ApiFilterAssetLoader(this._repository, this._cache);

  final FilterRepository _repository;
  final FilterAssetCache _cache;

  @override
  Future<String> assetPathFor(ArFilter filter) async {
    final access = await _repository.assetAccess(filter.id);
    final file = await _cache.fetch(access);
    return file.path;
  }
}
