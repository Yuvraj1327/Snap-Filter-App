import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../utils/app_logger.dart';
import '../data/ar_renderer_repository.dart';
import '../domain/ar_model_catalog.dart';
import '../domain/ar_transform.dart';
import '../domain/glb_inspector.dart';
import '../domain/renderer_models.dart';

/// Reads a bundled asset (overridable in tests).
typedef AssetBytesLoader = Future<Uint8List> Function(String assetPath);

final arRendererRepositoryProvider = Provider<ArRendererRepository>((ref) => MethodChannelArRendererRepository());

final assetBytesLoaderProvider = Provider<AssetBytesLoader>((ref) => (path) async => (await rootBundle.load(path)).buffer.asUint8List());

final arRendererControllerProvider = NotifierProvider.autoDispose<ArRendererController, ArRendererState>(ArRendererController.new);

class ArRendererState {
  const ArRendererState({
    this.phase = RendererPhase.idle,
    this.ready,
    this.unavailableReason,
    this.selected,
    this.modelVisible = true,
    this.loading = false,
    this.loaded,
    this.report,
    this.loadErrorCode,
    this.adjust = ModelAdjust.defaults,
    this.recenter = true,
    this.followHeadPose = false,
    this.mirrored = false,
    this.stats = RendererStats.zero,
    this.errors = const [],
    this.poseInputsSent = 0,
  });

  final RendererPhase phase;
  final RendererReady? ready;
  final String? unavailableReason;
  final ArModel? selected;
  final bool modelVisible;
  final bool loading;

  /// The model that is on the GPU now (null while loading, after an error, or when nothing is selected).
  final ModelLoadResult? loaded;

  /// What the GLB contains, read in Dart (independent of the renderer).
  final GlbReport? report;
  final String? loadErrorCode;
  final ModelAdjust adjust;

  /// Pivot about the bounding-box centre (neutral preview).
  final bool recenter;

  /// Forward the tracker's REAL head pose to the renderer (interface test; the placement itself is phase 4).
  final bool followHeadPose;
  final bool mirrored;
  final RendererStats stats;

  /// The latest GPU / resource errors, newest last (bounded).
  final List<String> errors;
  final int poseInputsSent;

  ArRendererState copyWith({
    RendererPhase? phase,
    RendererReady? ready,
    String? unavailableReason,
    ArModel? selected,
    bool clearSelected = false,
    bool? modelVisible,
    bool? loading,
    ModelLoadResult? loaded,
    bool clearLoaded = false,
    GlbReport? report,
    bool clearReport = false,
    String? loadErrorCode,
    bool clearLoadError = false,
    ModelAdjust? adjust,
    bool? recenter,
    bool? followHeadPose,
    bool? mirrored,
    RendererStats? stats,
    List<String>? errors,
    int? poseInputsSent,
  }) =>
      ArRendererState(
        phase: phase ?? this.phase,
        ready: ready ?? this.ready,
        unavailableReason: unavailableReason ?? this.unavailableReason,
        selected: clearSelected ? null : (selected ?? this.selected),
        modelVisible: modelVisible ?? this.modelVisible,
        loading: loading ?? this.loading,
        loaded: clearLoaded ? null : (loaded ?? this.loaded),
        report: clearReport ? null : (report ?? this.report),
        loadErrorCode: clearLoadError ? null : (loadErrorCode ?? this.loadErrorCode),
        adjust: adjust ?? this.adjust,
        recenter: recenter ?? this.recenter,
        followHeadPose: followHeadPose ?? this.followHeadPose,
        mirrored: mirrored ?? this.mirrored,
        stats: stats ?? this.stats,
        errors: errors ?? this.errors,
        poseInputsSent: poseInputsSent ?? this.poseInputsSent,
      );
}

/// Drives the native renderer for the screen that watches it. It never touches a camera and never blocks: model reads and
/// loads happen natively; this class only sequences requests and keeps the state.
///
/// Auto-disposed: leaving the screen drops every subscription. The native surface is released by the platform view itself.
class ArRendererController extends Notifier<ArRendererState> {
  late ArRendererRepository _repo;
  late AssetBytesLoader _assets;
  StreamSubscription<RendererReady>? _ready;
  StreamSubscription<RendererStats>? _stats;
  StreamSubscription<RendererErrorEvent>? _errors;
  bool _disposed = false;

  /// Latest-wins token for model selection: a slow older load never overwrites a newer choice.
  int _loadToken = 0;
  static const _maxErrors = 20;

  @override
  ArRendererState build() {
    _repo = ref.watch(arRendererRepositoryProvider);
    _assets = ref.watch(assetBytesLoaderProvider);
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _loadToken++;
      _ready?.cancel();
      _stats?.cancel();
      _errors?.cancel();
    });
    _ready = _repo.ready.listen(_onReady);
    _stats = _repo.stats.listen((s) {
      if (!_disposed) state = state.copyWith(stats: s);
    });
    _errors = _repo.errors.listen((e) => _addError('${e.code}${e.detail == null ? '' : ': ${e.detail}'}${e.fatal ? ' (fatal)' : ''}'));
    Future.microtask(_checkAvailability);
    return const ArRendererState(phase: RendererPhase.starting);
  }

  Future<void> _checkAvailability() async {
    final a = await _repo.availability();
    if (_disposed) return;
    if (!a.available) state = state.copyWith(phase: RendererPhase.unavailable, unavailableReason: a.reason ?? 'unknown');
  }

  /// The native surface came up (also after the surface was recreated): push every setting again and reload the model, because a
  /// new native renderer starts empty.
  Future<void> _onReady(RendererReady r) async {
    if (_disposed) return;
    state = state.copyWith(phase: RendererPhase.ready, ready: r);
    try {
      await _repo.setMirrored(state.mirrored);
      await _repo.setRecenter(state.recenter);
      await _repo.setTransform(state.adjust.toTransform());
      await _repo.setVisible(state.modelVisible);
    } on RendererFailure catch (e) {
      _addError('${e.code} while restoring settings');
    }
    if (state.selected != null) unawaited(_loadSelected());
  }

  void _addError(String text) {
    if (_disposed) return;
    final list = [...state.errors, text];
    state = state.copyWith(errors: list.length > _maxErrors ? list.sublist(list.length - _maxErrors) : list);
  }

  /// Chooses and loads [model]. Safe to call repeatedly and rapidly: only the last choice ends up on screen.
  Future<void> selectModel(ArModel model) async {
    state = state.copyWith(selected: model, clearLoaded: true, clearReport: true, clearLoadError: true, loading: true);
    await _loadSelected();
  }

  Future<void> _loadSelected() async {
    final model = state.selected;
    if (model == null || _disposed) return;
    final token = ++_loadToken;
    state = state.copyWith(loading: true, clearLoaded: true, clearLoadError: true);

    // 1. Inspect in Dart first: a missing or corrupt file is reported precisely and never reaches the native loader.
    final GlbReport report;
    try {
      final bytes = await _assets(model.assetPath);
      report = GlbInspector.inspect(bytes);
    } on GlbFormatException catch (e) {
      if (token == _loadToken) _fail(e.code);
      return;
    } on Object catch (e) {
      AppLogger.error('Reading model ${model.id} failed', e);
      if (token == _loadToken) _fail('model_missing');
      return;
    }
    if (token != _loadToken || _disposed) return;
    state = state.copyWith(report: report);
    if (report.unsupportedRequiredExtensions.isNotEmpty) {
      _fail('model_unsupported');
      return;
    }
    if (state.phase != RendererPhase.ready) return; // loads as soon as the surface reports ready

    // 2. Native load (parse, texture decode, GPU upload off the UI thread).
    try {
      final result = await _repo.loadModel(model, recenter: state.recenter);
      if (token != _loadToken || _disposed) return;
      state = state.copyWith(loaded: result, loading: false);
    } on RendererFailure catch (e) {
      if (e.isSuperseded || token != _loadToken || _disposed) return;
      _fail(e.code);
    }
  }

  void _fail(String code) {
    if (_disposed) return;
    state = state.copyWith(loading: false, loadErrorCode: code, clearLoaded: true);
    _addError('model load failed: $code');
  }

  Future<void> setVisible(bool visible) async {
    state = state.copyWith(modelVisible: visible);
    await _safe(() => _repo.setVisible(visible));
  }

  /// Applies a new user transform. The newest value wins on the native side, so dragging a slider cannot queue up work.
  Future<void> updateAdjust(ModelAdjust adjust) async {
    state = state.copyWith(adjust: adjust);
    await _safe(() => _repo.setTransform(adjust.toTransform()));
  }

  Future<void> resetAdjust() => updateAdjust(state.followHeadPose ? const ModelAdjust(z: 0) : ModelAdjust.defaults);

  Future<void> setRecenter(bool recenter) async {
    state = state.copyWith(recenter: recenter);
    await _safe(() => _repo.setRecenter(recenter));
  }

  Future<void> setMirrored(bool mirrored) async {
    state = state.copyWith(mirrored: mirrored);
    await _safe(() => _repo.setMirrored(mirrored));
  }

  /// Whether the REAL tracked head pose is forwarded to the renderer. The adjust transform then becomes head-relative.
  Future<void> setFollowHeadPose(bool follow) async {
    state = state.copyWith(followHeadPose: follow);
    if (!follow) await _safe(() => _repo.setHeadPose(null));
    await updateAdjust(follow ? const ModelAdjust(z: 0) : ModelAdjust.defaults);
  }

  /// Offers one tracker frame's pose. Does nothing unless following is on; clears the pose when the face is gone (null).
  Future<void> feedHeadPose(HeadPoseInput? input) async {
    if (!state.followHeadPose || _disposed) return;
    await _safe(() => _repo.setHeadPose(input));
    if (input != null && !_disposed) state = state.copyWith(poseInputsSent: state.poseInputsSent + 1);
  }

  Future<void> setActive(bool active) => _safe(() => _repo.setActive(active));

  Future<void> unloadModel() async {
    _loadToken++;
    state = state.copyWith(clearSelected: true, clearLoaded: true, clearReport: true, clearLoadError: true, loading: false);
    await _safe(_repo.unloadModel);
  }

  Future<void> _safe(Future<void> Function() call) async {
    try {
      await call();
    } on RendererFailure catch (e) {
      // `renderer_not_ready` before the surface exists is expected and re-synchronised on `ready`.
      if (e.code != 'renderer_not_ready') _addError('${e.code}${e.message == null ? '' : ': ${e.message}'}');
    }
  }
}
