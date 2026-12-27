import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/connectivity/connectivity_controller.dart';
import '../../../core/errors/app_exception.dart';
import '../../../utils/app_logger.dart';
import '../../custom_ar/face_tracking/application/face_tracking_controller.dart' show faceTrackingRepositoryProvider;
import '../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../custom_ar/prototype/data/custom_ar_camera_service.dart';
import '../../custom_ar/prototype/data/custom_ar_engine.dart';
import '../../custom_ar/prototype/domain/custom_ar_catalog.dart' show LookSlot;
import '../../custom_ar/prototype/data/custom_ar_model_store.dart' show CustomArModelException;
import '../../custom_ar/renderer/application/ar_renderer_controller.dart' show arRendererRepositoryProvider;
import '../../filters/application/filter_providers.dart';
import '../../filters/data/api_filter_asset_loader.dart';
import '../../filters/data/bundled_filters.dart';
import '../../gallery/application/gallery_providers.dart';
import '../../gallery/data/gallery_saver.dart';
import '../../gallery/data/photo_processor.dart';
import '../../gallery/domain/photo_models.dart';
import '../ar/adaptive_throttle.dart';
import '../ar/ar_engine.dart';
import '../ar/camera_kit_ar_engine.dart';
import '../ar/face_tracking_stabilizer.dart';
import '../ar/overlay_ar_engine.dart';
import '../data/camera_kit_bridge.dart';
import '../data/camera_kit_camera_service.dart';
import '../data/camera_plugin_service.dart';
import '../data/camera_service.dart';
import '../data/face_tracker.dart';
import '../data/filter_asset_loader.dart';
import '../data/mlkit_face_tracker.dart';
import '../../filters/domain/explore_filter.dart';
import '../domain/ar_models.dart';
import '../domain/camera_models.dart';
import '../domain/face_models.dart';
import 'camera_state.dart';

// -- Dependencies (overridden in tests) -------------------------------------

final cameraServiceProvider = Provider.autoDispose<CameraService>((ref) {
  final CameraService service = CameraPluginService();
  ref.onDispose(() => unawaited(service.close()));
  return service;
});

final faceTrackerProvider = Provider.autoDispose<FaceTracker>((ref) {
  final tracker = MlKitFaceTracker();
  ref.onDispose(() => unawaited(tracker.close()));
  return tracker;
});

/// The free 2D overlay engine (the fallback whenever Snap Camera Kit is unavailable).
final arEngineProvider = Provider.autoDispose<ArEngine>((ref) {
  final engine = OverlayArEngine(normalize: ref.read(photoProcessorProvider).normalize);
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

// -- Snap Camera Kit (Android) -----------------------------------------------
// Camera Kit owns the camera while it is active, so these are only used instead of
// [cameraServiceProvider] / [arEngineProvider], never next to them.

/// The native bridge. Reports "unavailable" off Android or without a configured token.
final cameraKitBridgeProvider = Provider<CameraKitBridge>((ref) => MethodChannelCameraKitBridge());

final cameraKitServiceProvider = Provider.autoDispose<CameraService>(
  (ref) => CameraKitCameraService(ref.watch(cameraKitBridgeProvider)),
);

final cameraKitEngineProvider = Provider.autoDispose<CameraKitArEngine>(
  (ref) => CameraKitArEngine(ref.watch(cameraKitBridgeProvider)),
);

// -- Custom 3D engine (phase 4 prototype) -------------------------------------
// Like Camera Kit it owns the camera while active, so it is used instead of the other two pairs, never next to them.

final customArCameraServiceProvider = Provider.autoDispose<CustomArCameraService>(
  (ref) => CustomArCameraService(
    tracking: ref.watch(faceTrackingRepositoryProvider),
    renderer: ref.watch(arRendererRepositoryProvider),
  ),
);

final customArEngineProvider = Provider.autoDispose<CustomArEngine>((ref) {
  final engine = CustomArEngine(
    renderer: ref.watch(arRendererRepositoryProvider),
    loadLibrary: () => ref.read(customArLibraryProvider.future),
    // A model saved on the device never lets the app work offline: without a verified connection nothing is opened from the cache.
    resolveModel: (spec) {
      if (ref.read(connectivityControllerProvider).isOffline) throw const CustomArModelException('offline');
      return ref.read(customArModelStoreProvider).ensure(spec);
    },
  );
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

/// Read lazily (only when a filter is selected), never watched by the controller:
/// opening the camera must not require the API client or an auth session.
final filterAssetLoaderProvider = Provider<FilterAssetLoader>(
  // Bundled filters come straight from the app; everything else is downloaded.
  (ref) => BundledFilterAssetLoader(
    ref.watch(bundledFiltersProvider),
    ApiFilterAssetLoader(
      ref.watch(filterRepositoryProvider),
      ref.watch(filterAssetCacheProvider),
    ),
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
  late CameraService _overlayCamera;
  late ArEngine _overlayEngine;
  late CameraService _kitCamera;
  late CameraKitArEngine _kitEngine;
  late CameraKitBridge _kitBridge;
  late CustomArCameraService _customCamera;
  late CustomArEngine _customEngine;

  /// Whether the custom 3D engine can run here (asked once; the answer does not change while the app runs).
  bool? _customOk;

  /// The camera and engine in use. Always a matching pair: the Camera Kit pair, the custom 3D pair, or the 2D overlay pair.
  /// Only one camera session is ever open; [initialize] picks the pair before opening anything.
  late CameraService _camera;
  late ArEngine _engine;

  late FaceTracker _tracker;
  late PhotoProcessor _processor;
  late GallerySaver _saver;

  /// The engine the user asked for (Explore's Try On, or the camera's 2D / Snap AR switch). Null = the default:
  /// Camera Kit whenever it is available. Kept across camera flips and background trips.
  CameraBackend? _preferred;

  /// Set once Camera Kit failed at runtime; the 2D engine is used until the screen is left.
  bool _kitFailed = false;

  /// Latest-wins token for filter selection (rapid taps, slow downloads).
  int _filterRequest = 0;

  final _stabilizer = FaceTrackingStabilizer();
  final _throttle = AdaptiveThrottle();
  bool _processing = false;
  bool _disposed = false;

  /// Bumped whenever the camera is (re)opened or closed so late frame results
  /// from the previous session are ignored.
  int _generation = 0;

  /// The camera / engine the screen should draw (they change when Camera Kit is chosen or fails).
  CameraService get activeCamera => _camera;
  ArEngine get activeEngine => _engine;

  /// The active engine runs the camera itself (Camera Kit): no frame analysis, nothing to compose.
  bool get _ownsCamera => _engine is CameraOwningArEngine;

  /// Camera Kit draws full-bleed itself; the plugin preview is cover-fitted by the screen.
  bool get previewFillsViewport => _ownsCamera;

  /// The Camera Kit engine, for the Lens list (valid whether or not it is the active one).
  CameraKitArEngine get kitEngine => _kitEngine;

  /// The custom 3D engine and its camera (valid whether or not they are the active pair), for the debug overlay.
  CustomArEngine get customEngine => _customEngine;
  CustomArCameraService get customCamera => _customCamera;

  @override
  CameraState build() {
    _overlayCamera = ref.watch(cameraServiceProvider);
    _overlayEngine = ref.watch(arEngineProvider);
    _kitCamera = ref.watch(cameraKitServiceProvider);
    _kitEngine = ref.watch(cameraKitEngineProvider);
    _kitBridge = ref.watch(cameraKitBridgeProvider);
    _customCamera = ref.watch(customArCameraServiceProvider);
    _customEngine = ref.watch(customArEngineProvider);
    _camera = _overlayCamera;
    _engine = _overlayEngine;
    _tracker = ref.watch(faceTrackerProvider);
    _processor = ref.watch(photoProcessorProvider);
    _saver = ref.watch(gallerySaverProvider);
    final kitEvents = _kitBridge.events.listen(_onKitEvent, onError: (Object _) {});
    final customChanges = _customEngine.changes.listen((_) => _syncCustomState());
    final customFailures = _customEngine.failures.listen(_onCustomFailure);
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      unawaited(kitEvents.cancel());
      unawaited(customChanges.cancel());
      unawaited(customFailures.cancel());
      // Leaving the screen must always release the camera (close is idempotent).
      unawaited(_camera.stopFrames().catchError((Object _) {}));
      unawaited(_camera.close());
    });
    return const CameraState();
  }

  /// Picks Camera Kit when it is configured and the device supports it, else the 2D engine, and makes
  /// sure the camera of the other one is closed first. A filter of one engine means nothing to the other.
  Future<void> _chooseBackend() async {
    final kitOk = !_kitFailed && (await _kitBridge.availability()).available;
    final customOk = await _customAvailable();
    // 3D AR (the custom engine) is the main camera: it is the default whenever it can run, unless the user picked another engine.
    final CameraBackend target;
    if ((_preferred == null || _preferred == CameraBackend.custom3d) && customOk) {
      target = CameraBackend.custom3d;
    } else if (kitOk && _preferred != CameraBackend.overlay) {
      target = CameraBackend.cameraKit;
    } else {
      target = CameraBackend.overlay;
    }
    final (nextCamera, nextEngine) = switch (target) {
      CameraBackend.custom3d => (_customCamera as CameraService, _customEngine as ArEngine),
      CameraBackend.cameraKit => (_kitCamera, _kitEngine),
      CameraBackend.overlay => (_overlayCamera, _overlayEngine),
    };
    if (!identical(nextCamera, _camera)) {
      final leavingCustom = identical(_camera, _customCamera);
      try {
        await _camera.stopFrames();
        await _camera.close();
      } on Object catch (e) {
        AppLogger.error('Could not close the previous camera', e);
      }
      if (leavingCustom) await _releaseCustom();
      _camera = nextCamera;
      _engine = nextEngine;
      state = state.copyWith(clearFilter: true, clearLoadingFilter: true, trackingActive: false);
    }
    state = state.copyWith(backend: target, kitAvailable: kitOk, customAvailable: customOk);
  }

  Future<bool> _customAvailable() async {
    final known = _customOk;
    if (known != null) return known;
    bool ok;
    try {
      ok = await _customCamera.isAvailable();
    } on Object catch (e) {
      AppLogger.error('Custom 3D availability check failed', e);
      ok = false;
    }
    return _customOk = ok;
  }

  /// The custom 3D camera was closed for good (switching engines): its filters are gone with its surface.
  Future<void> _releaseCustom() async {
    _customEngine.onSurfaceGone();
    try {
      await _customEngine.applyFilter(null);
    } on Object catch (e) {
      AppLogger.error('Could not clear the custom 3D filters', e);
    }
  }

  /// Mirrors the engine's slots into the state (also when a load failed and its filter was taken off again).
  void _syncCustomState() {
    if (_disposed || !identical(_engine, _customEngine)) return;
    final active = _customEngine.active;
    final primary = _customEngine.primary;
    state = primary == null
        ? state.copyWith(clearFilter: true)
        : state.copyWith(activeFilter: primary, customActiveIds: {for (final f in active.values) f.id});
  }

  void _onCustomFailure(CustomArFailure failure) {
    if (_disposed) return;
    final kind = switch (failure.code) {
      'offline' => CameraNoticeKind.filterOffline, // not downloaded yet and no connection
      'no_access' => CameraNoticeKind.filterGone, // withdrawn from the catalogue meanwhile
      'download_failed' || 'corrupt' => CameraNoticeKind.filterLoadFailed,
      _ => CameraNoticeKind.filterApplyFailed,
    };
    if (kind == CameraNoticeKind.filterGone) ref.read(filtersRevisionProvider.notifier).bump();
    state = state.copyWith(notice: CameraNotice(kind, filterName: failure.filter.name), clearLoadingFilter: true);
  }

  void _onKitEvent(CameraKitEvent event) {
    if (_disposed || !event.isFatalError || !_ownsCamera) return;
    // Camera Kit cannot continue (rejected token, GL failure...): leave it for the 2D engine.
    AppLogger.error('Camera Kit failed (${event.code}); using the 2D engine');
    _kitFailed = true;
    unawaited(initialize());
  }

  // ---------------------------------------------------------------- lifecycle

  /// Opens the camera, and when it was opened by "Try On" starts in the engine that filter needs (2D overlay engine
  /// for a 2D filter, Camera Kit for a Snap / 3D Lens) and applies it. Only one camera is ever open: the engine is
  /// chosen before anything is opened.
  Future<void> startWith(TryOnRequest? request) async {
    if (request != null) _preferred = _backendFor(request.source);
    await initialize();
    if (request != null) await _applyRequest(request);
  }

  /// Try On while the camera is already open: switches the engine when the filter needs the other one.
  Future<void> tryOn(TryOnRequest request) async {
    if (!state.isReady || state.capturing || state.switching) return;
    if (_backendFor(request.source) != state.backend) await _switchBackend(_backendFor(request.source));
    await _applyRequest(request);
  }

  /// The camera's own 2D filters / Snap AR switch.
  Future<void> useBackend(CameraBackend backend) async {
    if (!state.isReady || state.capturing || state.switching || backend == state.backend) return;
    if (backend == CameraBackend.cameraKit && !state.kitAvailable) return;
    if (backend == CameraBackend.custom3d && !state.customAvailable) return;
    await _switchBackend(backend);
  }

  static CameraBackend _backendFor(FilterSource source) => source.usesCustomEngine
      ? CameraBackend.custom3d
      : (source.usesCameraKit ? CameraBackend.cameraKit : CameraBackend.overlay);

  Future<void> _switchBackend(CameraBackend backend) async {
    _preferred = backend;
    state = state.copyWith(switching: true);
    await _stopTracking();
    await initialize(); // closes the other camera first (see _chooseBackend), then opens this one
  }

  Future<void> _applyRequest(TryOnRequest request) async {
    if (!state.isReady) return;
    if (_backendFor(request.source) != state.backend) {
      // The engine this filter needs cannot run here (the 2D camera stays open).
      state = state.copyWith(
        notice: CameraNotice(
          request.source.usesCustomEngine ? CameraNoticeKind.customUnavailable : CameraNoticeKind.snapUnavailable,
          filterName: request.filter.name,
        ),
      );
      return;
    }
    await selectFilter(request.filter);
  }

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
      await _chooseBackend();
      if (_stale(generation)) return;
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
      if (identical(_camera, _customCamera)) await _customCamera.setFullDetail(state.debugOverlay);
      await _restoreFilter(generation);
    } on CameraFailure catch (e) {
      if (_stale(generation)) return;
      if (_ownsCamera && e.kind == CameraFailureKind.unavailable && !_kitFailed) {
        // Camera Kit could not start (not a permission problem): try again with the 2D engine.
        AppLogger.error('Camera Kit could not start: ${e.message}');
        _kitFailed = true;
        return initialize(facing: target);
      }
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

  /// Camera Kit forgets its Lens whenever the session is released (background, camera switch), so a
  /// filter that is still selected is applied again once the camera is back.
  Future<void> _restoreFilter(int generation) async {
    final filter = state.activeFilter;
    if (filter == null || !_ownsCamera) return;
    // The custom engine keeps its own slots and reloads them when its surface is back; applying again would toggle them off.
    if (identical(_engine, _customEngine)) return;
    try {
      await _engine.applyFilter(filter);
    } on Object catch (e) {
      AppLogger.error('Could not restore the Lens', e);
      if (_stale(generation)) return;
      state = state.copyWith(clearFilter: true);
    }
  }

  /// App went to the background (not merely a permission dialog or system
  /// overlay): release the camera and stop analysis.
  Future<void> onBackground() async {
    if (state.phase == CameraPhase.paused) return;
    _generation++;
    await _stopTracking();
    await _camera.close();
    if (identical(_camera, _customCamera)) _customEngine.onSurfaceGone();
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
      if (_ownsCamera) {
        // Camera Kit hands back the rendered, upright, correctly mirrored frame (Lens included).
        finalPath = rawPath;
      } else if (filter != null) {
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

  /// Complete Look: takes ONE layer (hairstyle, beard or moustache) off and leaves the others on the face. A no-op unless the
  /// custom 3D camera is the one open.
  Future<void> removeLookSlot(LookSlot slot) async {
    if (!state.isReady || state.capturing || !identical(_engine, _customEngine)) return;
    await _customEngine.removeSlot(slot);
  }

  /// Complete Look "Reset all": every layer off (the same as choosing "none" in the strip).
  Future<void> resetLook() => selectFilter(null);

  /// Developer diagnostic: draw tracked landmarks over the preview.
  Future<void> setDebugOverlay(bool enabled) async {
    state = state.copyWith(debugOverlay: enabled);
    if (identical(_camera, _customCamera)) {
      // The custom engine tracks natively: the overlay needs the landmark arrays and the renderer's own numbers.
      await _customCamera.setFullDetail(enabled);
      await _customEngine.setDebug(enabled);
      return;
    }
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
      // A Snap Lens is fetched by Camera Kit itself; only 2D pictures need a local file.
      final assetPath =
          _ownsCamera ? null : await ref.read(filterAssetLoaderProvider).assetPathFor(filter);
      if (superseded()) return;
      await _engine.applyFilter(filter, assetPath: assetPath);
      if (superseded()) return;
      if (identical(_engine, _customEngine)) {
        // Two independent slots: the engine says what is on now (a tap on the active one takes it off).
        state = state.copyWith(clearLoadingFilter: true);
        _syncCustomState();
      } else {
        state = state.copyWith(activeFilter: filter, clearLoadingFilter: true);
      }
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
    // Camera Kit tracks faces itself and never hands frames to Dart.
    final needed = !_ownsCamera && state.isReady && (state.activeFilter != null || state.debugOverlay);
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
