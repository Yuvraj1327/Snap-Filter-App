import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../utils/app_logger.dart';
import '../../filters/application/filter_providers.dart';
import '../../filters/data/api_filter_asset_loader.dart';
import '../../gallery/application/gallery_providers.dart';
import '../../gallery/data/gallery_saver.dart';
import '../../gallery/data/photo_processor.dart';
import '../../gallery/domain/photo_models.dart';
import '../ar/adaptive_throttle.dart';
import '../ar/ar_engine.dart';
import '../ar/face_tracking_stabilizer.dart';
import '../ar/overlay_ar_engine.dart';
import '../data/camera_plugin_service.dart';
import '../data/camera_service.dart';
import '../data/face_tracker.dart';
import '../data/filter_asset_loader.dart';
import '../data/mlkit_face_tracker.dart';
import '../domain/ar_models.dart';
import '../domain/camera_models.dart';
import '../domain/face_models.dart';
import 'camera_state.dart';

// -- Dependencies (overridden in tests) -------------------------------------

final cameraServiceProvider = Provider.autoDispose<CameraService>((ref) {
  final service = CameraPluginService();
  ref.onDispose(() => unawaited(service.close()));
  return service;
});

final faceTrackerProvider = Provider.autoDispose<FaceTracker>((ref) {
  final tracker = MlKitFaceTracker();
  ref.onDispose(() => unawaited(tracker.close()));
  return tracker;
});

/// The free 2D overlay engine. A vendor AR SDK (3D effects) can replace it behind the same interface.
final arEngineProvider = Provider.autoDispose<ArEngine>((ref) {
  final engine = OverlayArEngine(normalize: ref.read(photoProcessorProvider).normalize);
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

/// Read lazily (only when a filter is selected), never watched by the controller:
/// opening the camera must not require the API client or an auth session.
final filterAssetLoaderProvider = Provider<FilterAssetLoader>(
  (ref) => ApiFilterAssetLoader(
    ref.watch(filterRepositoryProvider),
    ref.watch(filterAssetCacheProvider),
  ),
);

final cameraControllerProvider =
    NotifierProvider.autoDispose<CameraScreenController, CameraState>(
        CameraScreenController.new);

// -- Controller -------------------------------------------------------------

/// Coordinates the camera, permission handling, face tracking and the AR engine
/// for the camera screen, including app lifecycle.
class CameraScreenController extends Notifier<CameraState> {
  // Held (via ref.watch in build) rather than read on demand: these providers
  // are auto-dispose, so an unwatched read would let Riverpod dispose and
  // recreate them mid-session, closing the camera under our feet.
  late CameraService _camera;
  late FaceTracker _tracker;
  late ArEngine _engine;
  late PhotoProcessor _processor;
  late GallerySaver _saver;

  /// Latest-wins token for filter selection (rapid taps, slow downloads).
  int _filterRequest = 0;

  final _stabilizer = FaceTrackingStabilizer();
  final _throttle = AdaptiveThrottle();
  bool _processing = false;
  bool _disposed = false;

  /// Bumped whenever the camera is (re)opened or closed so late frame results
  /// from the previous session are ignored.
  int _generation = 0;

  @override
  CameraState build() {
    _camera = ref.watch(cameraServiceProvider);
    _tracker = ref.watch(faceTrackerProvider);
    _engine = ref.watch(arEngineProvider);
    _processor = ref.watch(photoProcessorProvider);
    _saver = ref.watch(gallerySaverProvider);
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      // Leaving the screen must always release the camera (close is idempotent).
      unawaited(_camera.stopFrames().catchError((Object _) {}));
      unawaited(_camera.close());
    });
    return const CameraState();
  }

  // ---------------------------------------------------------------- lifecycle

  /// Opens the camera. Call when the screen appears and to retry after a failure.
  Future<void> initialize({CameraFacing? facing}) async {
    final target = facing ?? state.facing;
    final generation = ++_generation;
    state = state.copyWith(
      phase: CameraPhase.initializing,
      facing: target,
      clearMessage: true,
      trackingStatus: FaceTrackingStatus.idle,
      faceFrame: FaceFrame.empty,
    );
    try {
      await _engine.initialize();
      final setup = await _camera.open(target);
      if (_stale(generation)) {
        await _camera.close();
        return;
      }
      state = state.copyWith(
        phase: CameraPhase.ready,
        facing: setup.facing,
        previewAspectRatio: setup.previewAspectRatio,
        canSwitch: setup.canSwitch,
        supportsFlash: setup.supportsFlash,
        flash: CameraFlash.off,
        switching: false,
      );
      await _syncTracking();
    } on CameraFailure catch (e) {
      if (_stale(generation)) return;
      state = state.copyWith(
        phase: switch (e.kind) {
          CameraFailureKind.permissionDenied => CameraPhase.permissionDenied,
          CameraFailureKind.permissionRestricted => CameraPhase.permissionRestricted,
          CameraFailureKind.noCamera => CameraPhase.noCamera,
          CameraFailureKind.unavailable => CameraPhase.error,
        },
        switching: false,
        trackingActive: false,
      );
    } on Object catch (e, st) {
      AppLogger.error('Unexpected camera initialisation error', e, st);
      if (_stale(generation)) return;
      state = state.copyWith(
        phase: CameraPhase.error,
        switching: false,
      );
    }
  }

  /// App went to the background (not merely a permission dialog or system
  /// overlay): release the camera and stop analysis.
  Future<void> onBackground() async {
    if (state.phase == CameraPhase.paused) return;
    _generation++;
    await _stopTracking();
    await _camera.close();
    state = state.copyWith(
      phase: CameraPhase.paused,
      trackingStatus: FaceTrackingStatus.idle,
      faceFrame: FaceFrame.empty,
      capturing: false,
      switching: false,
    );
  }

  /// App returned from the background: reopen the camera. This also re-checks
  /// permission, so a user who just enabled it in Settings gets straight in.
  /// Only acts after a genuine [onBackground], so it can never re-trigger the
  /// permission prompt in a loop.
  Future<void> onForeground() async {
    if (state.phase != CameraPhase.paused) return;
    await initialize();
  }

  // ----------------------------------------------------------------- controls

  Future<void> switchCamera() async {
    if (!state.isReady || !state.canSwitch || state.switching || state.capturing) return;
    state = state.copyWith(switching: true);
    await _stopTracking();
    await initialize(facing: state.facing.opposite);
  }

  /// Cycles off -> auto -> on. No-op when flash is unsupported.
  Future<void> cycleFlash() async {
    if (!state.isReady || !state.supportsFlash) return;
    final next = state.flash.next;
    try {
      await _camera.setFlash(next);
      state = state.copyWith(flash: next);
    } on Object catch (e) {
      AppLogger.error('Flash change failed', e);
      // The device cannot do it after all: hide the control rather than lie.
      state = state.copyWith(
        supportsFlash: false,
        flash: CameraFlash.off,
        notice: const CameraNotice(CameraNoticeKind.flashUnavailable),
      );
    }
  }

  /// Takes a photo and saves it to the device gallery. Never uploads it.
  ///
  /// With a filter active the saved image must be the AR-rendered composite; if
  /// the engine cannot produce one, nothing is saved (never the unfiltered
  /// image). Returns null when ignored (not ready / already capturing).
  Future<CaptureOutcome?> capture() async {
    if (!state.isReady || state.capturing) return null;
    final filter = state.activeFilter;
    final mirror = state.facing == CameraFacing.front;
    state = state.copyWith(capturing: true, clearMessage: true);

    String? rawPath;
    String? finalPath;
    try {
      rawPath = await _camera.capture();
      if (filter != null) {
        if (!_engine.capabilities.compositesCapture) {
          throw const _CaptureRejected(CaptureFailureReason.filterUnsupported);
        }
        finalPath = await _engine.composeCapture(rawPath);
        if (finalPath == rawPath) {
          // The engine handed back the camera's own image: not a composite.
          throw const _CaptureRejected(CaptureFailureReason.filterNotApplied);
        }
      } else {
        finalPath = await _processor.normalize(rawPath, mirror: mirror);
      }
      final saved = await _saver.save(finalPath);
      if (!_disposed) state = state.copyWith(capturing: false, lastSavedName: saved.name);
      return CaptureOutcome.saved(saved.name);
    } on _CaptureRejected catch (e) {
      return _captureFailed(e.reason);
    } on CameraFailure catch (e) {
      AppLogger.error('Capture failed: ${e.message}');
      return _captureFailed(CaptureFailureReason.failed);
    } on PhotoFailure catch (e) {
      return _captureFailed(CaptureFailureReason.photo, photo: e);
    } on ArEngineUnavailable catch (_) {
      return _captureFailed(CaptureFailureReason.filterUnsupported);
    } on Object catch (e, st) {
      AppLogger.error('Capture failed', e, st);
      return _captureFailed(CaptureFailureReason.failed);
    } finally {
      // Temporary files only (the gallery copy is independent). Not awaited, so
      // the user's confirmation never waits on disk cleanup.
      unawaited(_deleteQuietly(rawPath));
      if (finalPath != rawPath) unawaited(_deleteQuietly(finalPath));
    }
  }

  CaptureOutcome _captureFailed(CaptureFailureReason reason, {PhotoFailure? photo}) {
    // Photo failures are reported through the returned outcome (the screen
    // decides how to present them), so state.notice stays clear.
    if (!_disposed) state = state.copyWith(capturing: false);
    return CaptureOutcome.failed(reason, photoFailure: photo);
  }

  Future<void> _deleteQuietly(String? path) async {
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } on Object catch (e) {
      AppLogger.error('Could not delete temporary photo', e);
    }
  }

  void clearMessage() => state = state.copyWith(clearMessage: true);

  /// Developer diagnostic: draw tracked landmarks over the preview.
  Future<void> setDebugOverlay(bool enabled) async {
    state = state.copyWith(debugOverlay: enabled);
    await _syncTracking();
  }

  /// Activates [filter] (or clears it with null) without restarting the camera.
  ///
  /// The last tap wins: a slow download for an earlier filter never overrides a
  /// later choice. On any failure the previously active filter stays in place
  /// and [CameraState.message] says why.
  Future<void> selectFilter(ArFilter? filter) async {
    if (!state.isReady || state.capturing) return;
    final request = ++_filterRequest;
    bool superseded() => request != _filterRequest || _disposed;

    if (filter == null) {
      try {
        await _engine.applyFilter(null);
      } on Object catch (e) {
        AppLogger.error('Could not clear filter', e);
      }
      if (superseded()) return;
      state = state.copyWith(clearFilter: true, clearLoadingFilter: true);
      await _syncTracking();
      return;
    }

    // Do not download a filter that cannot be shown.
    if (!_engine.capabilities.rendersFilters) {
      state = state.copyWith(
        notice: const CameraNotice(CameraNoticeKind.engineUnavailable),
        clearLoadingFilter: true,
      );
      return;
    }

    state = state.copyWith(loadingFilterId: filter.id);
    try {
      final assetPath = await ref.read(filterAssetLoaderProvider).assetPathFor(filter);
      if (superseded()) return;
      await _engine.applyFilter(filter, assetPath: assetPath);
      if (superseded()) return;
      state = state.copyWith(activeFilter: filter, clearLoadingFilter: true);
      await _syncTracking();
    } on ArEngineUnavailable catch (_) {
      if (superseded()) return;
      state = state.copyWith(
        notice: const CameraNotice(CameraNoticeKind.engineUnavailable),
        clearLoadingFilter: true,
      );
    } on AppException catch (e) {
      if (superseded()) return;
      final gone = e.statusCode == 404;
      if (gone) ref.read(filtersRevisionProvider.notifier).bump();
      state = state.copyWith(
        notice: CameraNotice(
          gone
              ? CameraNoticeKind.filterGone
              : (e.isNetworkProblem
                  ? CameraNoticeKind.filterOffline
                  : CameraNoticeKind.filterLoadFailed),
          filterName: filter.name,
        ),
        clearLoadingFilter: true,
      );
    } on Object catch (e, st) {
      AppLogger.error('Filter ${filter.id} failed to apply', e, st);
      if (superseded()) return;
      state = state.copyWith(
        notice: CameraNotice(CameraNoticeKind.filterApplyFailed, filterName: filter.name),
        clearLoadingFilter: true,
      );
    }
  }

  // ----------------------------------------------------------------- tracking

  /// Face analysis costs CPU/battery, so it only runs when something needs it:
  /// an active filter or the debug overlay.
  Future<void> _syncTracking() async {
    final needed = state.isReady && (state.activeFilter != null || state.debugOverlay);
    if (needed && !state.trackingActive) {
      _stabilizer.reset();
      final generation = _generation;
      state = state.copyWith(
        trackingActive: true,
        trackingStatus: FaceTrackingStatus.searching,
      );
      try {
        await _camera.startFrames((frame) => _onFrame(frame, generation));
      } on Object catch (e) {
        AppLogger.error('Could not start frame analysis', e);
        state = state.copyWith(
          trackingActive: false,
          trackingStatus: FaceTrackingStatus.idle,
          notice: const CameraNotice(CameraNoticeKind.trackingUnavailable),
        );
      }
    } else if (!needed && state.trackingActive) {
      await _stopTracking();
    }
  }

  Future<void> _stopTracking() async {
    if (!state.trackingActive) return;
    state = state.copyWith(
      trackingActive: false,
      trackingStatus: FaceTrackingStatus.idle,
      faceFrame: FaceFrame.empty,
    );
    try {
      await _camera.stopFrames();
    } on Object catch (e) {
      AppLogger.error('Could not stop frame analysis', e);
    }
  }

  Future<void> _onFrame(CameraFrame frame, int generation) async {
    if (_processing || _stale(generation) || !state.trackingActive) return;
    final now = DateTime.now();
    if (!_throttle.shouldProcess(now)) return;
    _processing = true;
    _throttle.started(now);
    final watch = Stopwatch()..start();
    try {
      final result = await _tracker.process(frame);
      if (_stale(generation) || !state.trackingActive) return;
      final status = _stabilizer.update(result.faces.length, DateTime.now());
      _engine.onFaces(result);
      state = state.copyWith(trackingStatus: status, faceFrame: result);
    } on Object catch (e) {
      // One bad frame must never take the camera down.
      AppLogger.error('Face tracking frame failed', e);
    } finally {
      _throttle.finished(watch.elapsed);
      _processing = false;
    }
  }

  bool _stale(int generation) => _disposed || generation != _generation;
}

/// Internal: a capture the controller itself decided not to save.
class _CaptureRejected implements Exception {
  const _CaptureRejected(this.reason);

  final CaptureFailureReason reason;
}
