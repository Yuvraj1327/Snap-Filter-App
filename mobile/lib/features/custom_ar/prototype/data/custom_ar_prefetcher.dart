import 'dart:async';

import '../../../../utils/app_logger.dart';
import '../domain/custom_ar_catalog.dart';
import 'custom_ar_model_store.dart';

/// Saves the downloadable 3D models on the device in the background, while the app is online, so a look opens without waiting.
///
/// This replaces the old manual "download 3D filters" step. It is only a speed-up: **a saved model never lets the app work
/// offline** (the whole app is blocked without a verified connection, and the engine refuses to open a model while offline).
///
/// Policy (conservative, because it spends the user's data and storage):
///  * only on an unmetered network (Wi-Fi / ethernet): on mobile data a model is fetched only when the user picks it;
///  * one model at a time, stopping as soon as the connection is gone or the app is signed out;
///  * never past [budgetBytes] in total (the store's own 400 MB limit still applies on top);
///  * a failed model is skipped for this run, never retried in a loop.
class CustomArPrefetcher {
  CustomArPrefetcher({
    required this.store,
    required this.canRun,
    required this.onStored,
    this.budgetBytes = 120 * 1024 * 1024,
  });

  final CustomArModelStore store;

  /// True while the connection is verified, unmetered and the user is signed in. Checked before every model.
  final bool Function() canRun;

  /// Called after each model was stored (Settings refreshes its numbers).
  final void Function() onStored;
  final int budgetBytes;

  bool _running = false;
  final _skipped = <String>{};

  bool get running => _running;

  /// Downloads what is missing from [specs]. Returns how many models were stored. Overlapping calls are ignored.
  Future<int> run(Iterable<CustomArFilterSpec> specs) async {
    if (_running) return 0;
    _running = true;
    var stored = 0;
    try {
      var used = await store.sizeBytes();
      for (final spec in specs) {
        if (!canRun()) break;
        final info = spec.model;
        if (spec.isBundled || info == null || _skipped.contains(spec.filterId)) continue;
        if (await store.isCached(spec)) continue;
        if (used + info.bytes > budgetBytes) continue; // a smaller one may still fit
        try {
          await store.ensure(spec);
          used += info.bytes;
          stored++;
          onStored();
        } on CustomArModelException catch (e) {
          AppLogger.error('Background save of a 3D model stopped: ${e.code}');
          if (e.code == 'offline') break; // the connection went away: the next online moment starts again
          _skipped.add(spec.filterId);
        }
      }
    } on Object catch (e) {
      AppLogger.error('Background save of 3D models failed', e);
    } finally {
      _running = false;
    }
    return stored;
  }
}
