import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter/widgets.dart';

import '../../../../utils/app_logger.dart';
import '../../../camera/ar/ar_engine.dart';
import '../../../camera/domain/ar_models.dart';
import '../../../camera/domain/face_models.dart';
import '../../renderer/data/ar_renderer_repository.dart';
import '../../renderer/domain/ar_fit_profile.dart';
import '../../renderer/domain/renderer_models.dart';
import '../../renderer/presentation/ar_renderer_surface.dart';
import '../domain/custom_ar_catalog.dart';
import '../domain/look_rules.dart';
import 'custom_ar_bundled.dart';
import 'custom_ar_model_store.dart';

/// Reads and validates `assets/models/3d/fit.json`.
Future<ArFitProfiles> loadArFitProfiles([AssetBundle? bundle]) async {
  final text = await (bundle ?? rootBundle).loadString('assets/models/3d/fit.json');
  return ArFitProfiles.parse((jsonDecode(text) as Map).cast<String, Object?>());
}

/// A custom filter that could not be shown after it was selected (the model failed to load).
class CustomArFailure {
  const CustomArFailure(this.filter, this.code);

  final ArFilter filter;
  final String code;
}

/// The custom 3D engine (phase 4): MediaPipe tracking + Filament rendering, both native. It owns the camera (through
/// `CustomArCameraService`), so it is a [CameraOwningArEngine]: the camera screen runs no frame analysis for it and a captured
/// photo already contains the filter.
///
/// Three independent layers ([LookSlot]): one hairstyle, one beard and one moustache, all fitted to the same tracked face. Choosing
/// a filter replaces the one in its layer; choosing the one that is already on removes it; [applyFilter] with null removes
/// everything. [LookSelection.choose] keeps a look from drawing a moustache twice (a beard that has its own moustache and a
/// separate moustache never share the face). Models are loaded natively, fitted to the tracked face automatically and hidden
/// whenever the face is lost; Dart only chooses what is on.
///
/// The native surface does not exist until the camera screen shows it. A filter chosen before that is remembered and loaded when
/// the renderer announces `ready` (which also happens again after the surface was recreated).
class CustomArEngine implements CameraOwningArEngine {
  CustomArEngine({
    required ArRendererRepository renderer,
    Future<ArFitProfiles> Function()? loadProfiles,
    Future<CustomArLibrary> Function()? loadLibrary,
    Future<File> Function(CustomArFilterSpec spec)? resolveModel,
  })  : _renderer = renderer,
        _loadProfiles = loadProfiles ?? loadArFitProfiles,
        _loadLibrary = loadLibrary ?? (() async => CustomArLibrary.merge(bundled: await loadBundledSpecs(), remote: const [])),
        _resolveModel = resolveModel;

  final ArRendererRepository _renderer;
  final Future<ArFitProfiles> Function() _loadProfiles;
  final Future<CustomArLibrary> Function() _loadLibrary;

  /// Makes a downloadable model's local file available (downloads, verifies and caches it). Null: only bundled models can be shown.
  final Future<File> Function(CustomArFilterSpec spec)? _resolveModel;

  /// The spec each filter that is on was chosen with (a spec can disappear from the catalogue while its filter is on).
  final Map<String, CustomArFilterSpec> _specs = {};

  ArFitProfiles? _profiles;
  Future<ArFitProfiles>? _profilesFuture;
  StreamSubscription<RendererReady>? _readySub;
  StreamSubscription<RendererErrorEvent>? _errorSub;
  bool _rendererReady = false;
  bool _disposed = false;
  bool _debug = false;

  /// What is on, by layer. Insertion order = the order the filters were chosen.
  final Map<LookSlot, ArFilter> _active = {};
  final Map<LookSlot, int> _requests = {};
  final _failures = StreamController<CustomArFailure>.broadcast();
  final _conflicts = StreamController<LookConflict>.broadcast();
  final _changes = StreamController<void>.broadcast();

  @override
  ArCapabilities get capabilities => const ArCapabilities(
        engineName: 'Custom 3D (MediaPipe + Filament)',
        faceLandmarks2d: true,
        faceMesh3d: true,
        customFilters: false,
        rendersFilters: true,
        compositesCapture: true,
        multiFace: false,
        note: 'Native on-device tracking and 3D rendering; prototype quality models.',
      );

  /// The filters that are on: at most one hairstyle, one beard and one moustache.
  Map<LookSlot, ArFilter> get active => Map.unmodifiable(_active);

  /// The models that are on, as a look (the rules of [LookSelection] work on it).
  LookSelection get look => _look();

  LookSelection _look() {
    CustomArFilterSpec? of(LookSlot slot) {
      final f = _active[slot];
      return f == null ? null : _specs[f.id];
    }

    return LookSelection(hair: of(LookSlot.hair), beard: of(LookSlot.beard), moustache: of(LookSlot.moustache));
  }

  /// A choice changed or refused something else (a beard with its own moustache and a moustache are never both on).
  Stream<LookConflict> get conflicts => _conflicts.stream;

  /// The filter chosen last that is still on, or null.
  ArFilter? get primary => _active.isEmpty ? null : _active.values.last;

  /// Loads that failed (after the filter was already shown as selected).
  Stream<CustomArFailure> get failures => _failures.stream;

  /// Fires whenever [active] changes.
  Stream<void> get changes => _changes.stream;

  /// The renderer's development numbers (only while [setDebug] is on).
  Stream<RendererDebug> get debug => _renderer.debug;
  Stream<RendererStats> get stats => _renderer.stats;

  bool get rendererReady => _rendererReady;

  @override
  Future<void> initialize() async {
    if (_disposed) return;
    _readySub ??= _renderer.ready.listen(_onReady);
    _errorSub ??= _renderer.errors.listen((e) => AppLogger.error('Custom 3D renderer: ${e.code} ${e.detail ?? ''}'));
    _profilesFuture ??= _loadProfiles().then((p) => _profiles = p);
    try {
      await _profilesFuture;
    } on Object catch (e) {
      _profilesFuture = null; // try again next time
      AppLogger.error('Could not read the custom 3D fit profiles', e);
      throw const ArEngineUnavailable('The 3D fit data could not be read.');
    }
  }

  @override
  Future<void> applyFilter(ArFilter? filter, {String? assetPath}) async {
    if (_disposed) return;
    if (filter == null) {
      _active.clear();
      _specs.clear();
      _requests.updateAll((k, v) => v + 1); // any load still running is stale now
      _notify();
      if (_rendererReady) await _safe(() => _renderer.unloadSlot(null));
      return;
    }
    if (!filter.id.startsWith(customArFilterIdPrefix)) throw const ArEngineUnavailable('That is not a custom 3D filter.');
    await initialize();
    // The two prototype models are always known (no I/O); anything else comes from the library (bundled list + catalogue).
    final spec = _specs[filter.id] ?? CustomArCatalog.byFilterId(filter.id) ?? await _lookup(filter.id);
    if (spec == null) throw const ArEngineUnavailable('That is not a custom 3D filter.');
    if (spec.isBundled && _profiles?[spec.modelId] == null) throw const ArEngineUnavailable('This 3D filter has no fit data.');
    _specs[filter.id] = spec;
    final before = _look();
    final choice = before.choose(spec);
    if (choice.conflict != null && !_conflicts.isClosed) _conflicts.add(choice.conflict!);
    final slot = spec.slot;
    var loadNew = false;
    for (final s in LookSlot.values) {
      final was = before[s]?.filterId;
      final now = choice.look[s]?.filterId;
      if (was == now) continue;
      if (now == null) {
        // Taken off: by the user, or because the beard that was chosen already has a moustache.
        _active.remove(s);
        _requests[s] = (_requests[s] ?? 0) + 1;
        if (_rendererReady) await _safe(() => _renderer.unloadSlot(s.name));
      } else {
        loadNew = true;
      }
    }
    if (loadNew) {
      _active.remove(slot); // re-insert: it becomes the most recent
      _active[slot] = filter;
    }
    _notify();
    if (!loadNew) return;
    if (_rendererReady) {
      await _load(slot, filter);
    } else if (!spec.isBundled) {
      // The surface is not up yet (Explore's Try On opens the camera first): start the download now, so the model is usually ready
      // by the time the renderer is. A failure here is reported by the real load.
      unawaited(_profileFor(spec).then<void>((_) {}, onError: (Object _) {}));
    }
  }

  /// Takes one layer off (a hairstyle, a beard or a moustache) and leaves the others on.
  Future<void> removeSlot(LookSlot slot) async {
    if (_disposed || !_active.containsKey(slot)) return;
    _active.remove(slot);
    _requests[slot] = (_requests[slot] ?? 0) + 1;
    _notify();
    if (_rendererReady) await _safe(() => _renderer.unloadSlot(slot.name));
  }

  Future<CustomArFilterSpec?> _lookup(String filterId) async {
    try {
      return (await _loadLibrary()).byFilterId(filterId);
    } on Object catch (e) {
      AppLogger.error('Could not read the custom 3D library', e);
      return null;
    }
  }

  /// The fit profile of [spec], pointing at a file the native side can read: the bundled asset, or the downloaded, verified model.
  Future<ArFitProfile> _profileFor(CustomArFilterSpec spec) async {
    if (spec.isBundled) {
      final profile = _profiles?[spec.modelId];
      if (profile == null) throw const CustomArModelException('no_fit');
      return _inSlot(profile, spec);
    }
    final info = spec.model;
    final resolve = _resolveModel;
    if (info == null || resolve == null) throw const CustomArModelException('not_downloadable');
    final ArFitProfile fit;
    try {
      fit = ArFitProfile.fromJson(spec.modelId, {...info.fit, 'kind': spec.kind.name}, remote: true);
    } on FormatException catch (e) {
      throw CustomArModelException('bad_fit', e.message);
    }
    final file = await resolve(spec);
    return _inSlot(fit.withFile(file.path), spec);
  }

  /// A moustache is fitted like a beard but goes into its own native slot.
  static ArFitProfile _inSlot(ArFitProfile profile, CustomArFilterSpec spec) =>
      profile.slot == spec.slot.name ? profile : profile.inSlot(spec.slot.name);

  Future<void> _load(LookSlot kind, ArFilter filter) async {
    final request = (_requests[kind] ?? 0) + 1;
    _requests[kind] = request;
    bool stale() => _disposed || _requests[kind] != request || _active[kind]?.id != filter.id;
    final spec = _specs[filter.id];
    if (spec == null) return;
    try {
      final profile = await _profileFor(spec);
      if (stale()) return; // another choice (or "off") arrived while the model was downloading
      await _renderer.loadFitted(profile);
    } on CustomArModelException catch (e) {
      if (stale()) return;
      AppLogger.error('Custom 3D filter ${filter.id} unavailable: ${e.code}');
      _active.remove(kind);
      _notify();
      _failures.add(CustomArFailure(filter, e.code));
    } on RendererFailure catch (e) {
      if (e.code == 'superseded' || _disposed) return;
      if (e.code == 'renderer_not_ready') {
        _rendererReady = false; // keep the choice; it is loaded when `ready` arrives
        return;
      }
      if (_requests[kind] != request || _active[kind]?.id != filter.id) return;
      AppLogger.error('Custom 3D filter ${filter.id} failed: ${e.code}');
      _active.remove(kind);
      _notify();
      _failures.add(CustomArFailure(filter, e.code));
    }
  }

  void _onReady(RendererReady ready) {
    if (_disposed) return;
    _rendererReady = true;
    if (_profiles == null) return;
    // (Re)load everything that should be on: first start, or the surface was recreated and the GPU state is gone.
    for (final entry in _active.entries.toList()) {
      unawaited(_load(entry.key, entry.value));
    }
    if (_debug) unawaited(_safe(() => _renderer.setDebug(true)));
  }

  /// Turns the development numbers on or off.
  Future<void> setDebug(bool enabled) async {
    _debug = enabled;
    if (_rendererReady) await _safe(() => _renderer.setDebug(enabled));
  }

  /// Pause / resume drawing without freeing anything.
  Future<void> setActive(bool active) => _safe(() => _renderer.setActive(active));

  Future<void> _safe(Future<void> Function() call) async {
    try {
      await call();
    } on RendererFailure catch (e) {
      if (e.code == 'renderer_not_ready') {
        _rendererReady = false;
      } else {
        AppLogger.error('Custom 3D renderer call failed: ${e.code}');
      }
    } on Object catch (e) {
      AppLogger.error('Custom 3D renderer call failed', e);
    }
  }

  /// The library the engine resolves ids with (bundled and downloadable filters).
  Future<CustomArLibrary> library() => _loadLibrary();

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// The photo is composited natively from the live views, so there is nothing to draw in Dart.
  @override
  Future<String> composeCapture(String photoPath) async => photoPath;

  @override
  void onFaces(FaceFrame frame) {}

  /// The transparent 3D surface, stacked above the camera preview. It ignores touches.
  @override
  Widget buildOverlay(BuildContext context) => const IgnorePointer(child: ArRendererSurface());

  /// The surface is gone (camera closed / backgrounded): the next `ready` is a fresh start.
  void onSurfaceGone() => _rendererReady = false;

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _readySub?.cancel();
    await _errorSub?.cancel();
    _readySub = null;
    _errorSub = null;
    await _failures.close();
    await _conflicts.close();
    await _changes.close();
  }
}
