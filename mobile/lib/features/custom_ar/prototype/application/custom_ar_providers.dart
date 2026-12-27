import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../utils/app_logger.dart';
import '../../../filters/application/filter_providers.dart';
import '../data/custom_ar_bundled.dart';
import '../data/custom_ar_catalog_cache.dart';
import '../data/custom_ar_model_store.dart';
import '../data/custom_ar_prefetcher.dart';
import '../../../../core/connectivity/connectivity_controller.dart';
import '../../../../core/providers/providers.dart';
import '../domain/custom_ar_catalog.dart';

/// Disk store of downloaded 3D models: `<app support dir>/custom_ar_models/`. Application *support* (not cache): the OS must not
/// silently empty it while the user is offline, and it is not a place the user's photos or settings live in.
final customArModelStoreProvider = Provider<CustomArModelStore>((ref) {
  return CustomArModelStore(
    resolveDirectory: () async => Directory(p.join((await getApplicationSupportDirectory()).path, 'custom_ar_models')),
    // Read lazily: the store (and Settings, which only counts files) must not need the API client until a download happens.
    access: (id) => ref.read(filterRepositoryProvider).assetAccess(id),
    download: dioModelDownload(),
  );
});

/// Remembers the last downloadable list (overridden by an in-memory one in tests).
final customArCatalogCacheProvider = Provider<CustomArCatalogCache>((ref) => SharedPreferencesCustomArCatalogCache());

/// The filters bundled with the app (from `fit.json`).
final customArBundledProvider = FutureProvider<List<CustomArFilterSpec>>((ref) => loadBundledSpecs());

/// Downloadable filters of the catalogue; the last known list when offline. Never throws: no list just means no downloadable filters.
final customArRemoteProvider = FutureProvider<List<CustomArFilterSpec>>((ref) async {
  final revision = ref.watch(filtersRevisionProvider);
  final cache = ref.watch(customArCatalogCacheProvider);
  try {
    final summaries = await ref.watch(filterRepositoryProvider).customFilters(refresh: revision > 0);
    final specs = [for (final s in summaries) ?CustomArFilterSpec.fromSummary(s)];
    try {
      await cache.write(specs);
    } on Object catch (e) {
      AppLogger.error('Could not remember the 3D filter list', e);
    }
    return specs;
  } on Object catch (e) {
    AppLogger.error('Could not load the 3D filter list; using the last known one', e);
    return cache.read();
  }
});

/// Everything the custom 3D engine can show right now. Bundled filters are always there; downloadable ones are added once the
/// catalogue (or its remembered copy) is known.
final customArLibraryProvider = FutureProvider<CustomArLibrary>((ref) async {
  final bundled = await ref.watch(customArBundledProvider.future);
  final remote = await ref.watch(customArRemoteProvider.future);
  return CustomArLibrary.merge(bundled: bundled, remote: remote);
});

/// What is stored on the device (for Settings). Unreadable storage counts as empty.
final customArStoredProvider = FutureProvider.autoDispose<({int count, int bytes})>((ref) async {
  final store = ref.watch(customArModelStoreProvider);
  try {
    return (count: await store.count(), bytes: await store.sizeBytes());
  } on Object {
    return (count: 0, bytes: 0);
  }
});

/// Background saving of downloadable models (see [CustomArPrefetcher]). Started by `AppSessionServices` once the app is online.
final customArPrefetcherProvider = Provider<CustomArPrefetcher>((ref) {
  return CustomArPrefetcher(
    store: ref.watch(customArModelStoreProvider),
    canRun: () {
      final net = ref.read(connectivityControllerProvider);
      return net.isOnline && net.isUnmetered && ref.read(authControllerProvider).isAuthenticated;
    },
    onStored: () => ref.invalidate(customArStoredProvider),
  );
});

/// Runs one background save pass over the catalogue (a function, so a widget can call it with its own `ref`).
final customArPrefetchStarterProvider = Provider<Future<void> Function()>((ref) => () async {
      try {
        final remote = await ref.read(customArRemoteProvider.future);
        await ref.read(customArPrefetcherProvider).run(remote);
      } on Object catch (e) {
        AppLogger.error('Background save of 3D models could not start', e);
      }
    });
