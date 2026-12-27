import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:snap_filter_app/features/custom_ar/renderer/data/ar_renderer_repository.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_fit_profile.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_model_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/ar_transform.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';

/// Reads a bundled model straight from the project's `assets/` folder (what the app bundles), synchronously so it works under
/// the widget tests' fake clock.
Future<Uint8List> readAssetFromDisk(String assetPath) => Future.value(File(assetPath).readAsBytesSync());

ModelLoadResult fakeLoadResult(String id, {double loadMs = 120}) => ModelLoadResult(
      id: id,
      loadMs: loadMs,
      readMs: 3,
      parseMs: 20,
      entities: 3,
      renderables: 2,
      center: const [0, 0.06, 0],
      halfExtent: const [0.08, 0.07, 0.09],
    );

/// An in-memory [ArRendererRepository]: tests push events and inspect the calls. No GPU, no native code.
class FakeArRendererRepository implements ArRendererRepository {
  RendererAvailability availabilityResult = const RendererAvailability(true, glEsVersion: '3.2', filamentVersion: '1.75.1');
  RendererFailure? loadFailure;

  /// When set, `loadModel` waits for it (to race two loads).
  Map<String, Completer<void>> loadGates = {};

  final loads = <({String id, bool recenter})>[];
  final transforms = <ArTransform3D>[];
  final poses = <HeadPoseInput?>[];
  final visibility = <bool>[];
  final recenters = <bool>[];
  final mirrors = <bool>[];
  final actives = <bool>[];
  int unloadCalls = 0;
  RendererFailure? transformFailure;

  /// Phase 4 (fitted slots).
  final fitted = <ArFitProfile>[];
  final slotUnloads = <String?>[];
  final slotVisibility = <({String slot, bool visible})>[];
  final debugCalls = <bool>[];
  int composites = 0;
  CompositeResult compositeResult = const CompositeResult(path: '/tmp/composite.jpg', width: 1080, height: 1920, overlayDrawn: true);
  RendererFailure? compositeFailure;
  Map<String, Completer<void>> fitGates = {};

  final _ready = StreamController<RendererReady>.broadcast();
  final _debug = StreamController<RendererDebug>.broadcast();
  final _stats = StreamController<RendererStats>.broadcast();
  final _errors = StreamController<RendererErrorEvent>.broadcast();

  bool get hasReadyListener => _ready.hasListener;
  bool get hasStatsListener => _stats.hasListener;
  bool get hasErrorListener => _errors.hasListener;

  void pushReady([RendererReady? r]) => _ready.add(r ?? const RendererReady(backend: 'OPENGL', featureLevel: 'FEATURE_LEVEL_1', width: 1080, height: 2200));
  void pushStats(RendererStats s) => _stats.add(s);
  void pushError(RendererErrorEvent e) => _errors.add(e);

  @override
  Future<RendererAvailability> availability() async => availabilityResult;

  @override
  Future<ModelLoadResult> loadModel(ArModel model, {bool recenter = false}) async {
    loads.add((id: model.id, recenter: recenter));
    final gate = loadGates[model.id];
    if (gate != null) await gate.future;
    final f = loadFailure;
    if (f != null) throw f;
    return fakeLoadResult(model.id);
  }

  @override
  Future<ModelLoadResult> loadModelFile({required String id, required String path, bool recenter = false}) async {
    loads.add((id: id, recenter: recenter));
    final f = loadFailure;
    if (f != null) throw f;
    return fakeLoadResult(id);
  }

  @override
  Future<void> unloadModel() async => unloadCalls++;

  void pushDebug(RendererDebug d) => _debug.add(d);

  @override
  Future<ModelLoadResult> loadFitted(ArFitProfile profile) async {
    fitted.add(profile);
    final gate = fitGates[profile.id];
    if (gate != null) await gate.future;
    final f = loadFailure;
    if (f != null) throw f;
    return fakeLoadResult(profile.id);
  }

  @override
  Future<void> unloadSlot(String? slot) async => slotUnloads.add(slot);

  @override
  Future<void> setSlotVisible(String slot, bool visible) async => slotVisibility.add((slot: slot, visible: visible));

  @override
  Future<void> setDebug(bool enabled) async => debugCalls.add(enabled);

  /// Gallery photo try-on.
  StillPhotoResult stillResult = const StillPhotoResult(path: '/tmp/still.jpg', width: 900, height: 1200, found: true);
  RendererFailure? stillFailure;
  Completer<void>? stillGate;
  final stillPaths = <String>[];
  int stillPublishes = 0;
  final compositeBackgrounds = <String?>[];

  @override
  Future<StillPhotoResult> trackStill(String path) async {
    stillPaths.add(path);
    final gate = stillGate;
    if (gate != null) await gate.future;
    final f = stillFailure;
    if (f != null) throw f;
    return stillResult;
  }

  @override
  Future<bool> publishStill() async {
    stillPublishes++;
    return stillResult.found;
  }

  @override
  Future<CompositeResult> captureComposite({String? background}) async {
    compositeBackgrounds.add(background);
    composites++;
    final f = compositeFailure;
    if (f != null) throw f;
    return compositeResult;
  }

  @override
  Stream<RendererDebug> get debug => _debug.stream;

  @override
  Future<void> setVisible(bool visible) async => visibility.add(visible);

  @override
  Future<void> setTransform(ArTransform3D transform) async {
    final f = transformFailure;
    if (f != null) throw f;
    transforms.add(transform);
  }

  @override
  Future<void> setRecenter(bool recenter) async => recenters.add(recenter);

  @override
  Future<void> setHeadPose(HeadPoseInput? input) async => poses.add(input);

  @override
  Future<void> setMirrored(bool mirrored) async => mirrors.add(mirrored);

  @override
  Future<void> setActive(bool active) async => actives.add(active);

  @override
  Future<void> configure({double? fovY, double? lightIntensity}) async {}

  @override
  Stream<RendererReady> get ready => _ready.stream;

  @override
  Stream<RendererStats> get stats => _stats.stream;

  @override
  Stream<RendererErrorEvent> get errors => _errors.stream;
}
