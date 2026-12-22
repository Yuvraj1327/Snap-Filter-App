import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:snap_filter_app/features/camera/application/camera_controller.dart';
import 'package:snap_filter_app/features/camera/ar/ar_engine.dart';
import 'package:snap_filter_app/features/camera/ar/unconfigured_ar_engine.dart';
import 'package:snap_filter_app/features/filters/application/filter_providers.dart';
import 'package:snap_filter_app/features/gallery/application/gallery_providers.dart';
import 'package:snap_filter_app/features/gallery/data/gallery_saver.dart';
import 'package:snap_filter_app/features/gallery/data/photo_processor.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';
import 'package:snap_filter_app/features/camera/data/camera_service.dart';
import 'package:snap_filter_app/features/camera/data/face_tracker.dart';
import 'package:snap_filter_app/features/camera/data/filter_asset_loader.dart';
import 'package:snap_filter_app/features/camera/domain/ar_models.dart';
import 'package:snap_filter_app/features/filters/data/bundled_filters.dart';
import 'package:snap_filter_app/features/filters/data/filter_repository.dart';
import 'package:snap_filter_app/models/filter_models.dart';
import 'package:snap_filter_app/features/camera/domain/camera_models.dart';
import 'package:snap_filter_app/features/camera/domain/face_models.dart';

CameraFrame testFrame({bool mirrored = true}) => CameraFrame(
      bytes: Uint8List(4),
      width: 640,
      height: 480,
      bytesPerRow: 640,
      format: FramePixelFormat.nv21,
      rotationDegrees: 90,
      mirrored: mirrored,
    );

TrackedFace testFace({int id = 1}) => TrackedFace(
      boundingBox: const Rect.fromLTWH(100, 100, 200, 240),
      trackingId: id,
      points: const {FacePoint.leftEye: Offset(150, 180), FacePoint.rightEye: Offset(250, 180)},
    );

class FakeCameraService implements CameraService {
  FakeCameraService({this.facingResult});

  CameraFacing? facingResult;
  CameraFailure? openFailure;
  Object? openError;
  CameraFailure? captureFailure;
  Object? flashError;
  Object? startFramesError;
  bool canSwitch = true;
  bool supportsFlash = true;
  Duration openDelay = Duration.zero;

  /// When set, capture() returns this real path instead of a fake one.
  String? photoPath;

  final openedFacings = <CameraFacing>[];
  final flashSet = <CameraFlash>[];
  int closeCount = 0;
  int captureCount = 0;
  int startFramesCount = 0;
  int stopFramesCount = 0;
  int liveCameras = 0;
  int maxLiveCameras = 0;
  FrameCallback? _onFrame;

  bool get streaming => _onFrame != null;
  void emitFrame([CameraFrame? f]) => _onFrame?.call(f ?? testFrame());

  @override
  Future<CameraSetup> open(CameraFacing facing) async {
    await close();
    if (openDelay > Duration.zero) await Future<void>.delayed(openDelay);
    if (openFailure != null) throw openFailure!;
    if (openError != null) throw openError!;
    openedFacings.add(facing);
    liveCameras++;
    if (liveCameras > maxLiveCameras) maxLiveCameras = liveCameras;
    final actual = facingResult ?? facing;
    return CameraSetup(
      facing: actual,
      previewAspectRatio: 0.75,
      canSwitch: canSwitch,
      supportsFlash: supportsFlash && actual == CameraFacing.back,
    );
  }

  @override
  Widget buildPreview() => const ColoredBox(key: Key('fake-preview'), color: Colors.blueGrey);

  @override
  Future<void> setFlash(CameraFlash flash) async {
    if (flashError != null) throw flashError!;
    flashSet.add(flash);
  }

  @override
  Future<String> capture() async {
    if (captureFailure != null) throw captureFailure!;
    captureCount++;
    return photoPath ?? '/tmp/photo_$captureCount.jpg';
  }

  @override
  Future<void> startFrames(FrameCallback onFrame) async {
    if (startFramesError != null) throw startFramesError!;
    startFramesCount++;
    _onFrame = onFrame;
  }

  @override
  Future<void> stopFrames() async {
    stopFramesCount++;
    _onFrame = null;
  }

  @override
  Future<void> close() async {
    if (liveCameras > 0) liveCameras--;
    closeCount++;
    _onFrame = null;
  }
}

class FakeFaceTracker implements FaceTracker {
  final results = <FaceFrame>[];
  Object? error;
  int processed = 0;
  bool closed = false;
  FaceFrame fallback = const FaceFrame(faces: [], imageSize: Size(480, 640), mirrored: true);

  void showFaces(int count) => fallback = FaceFrame(
        faces: [for (var i = 0; i < count; i++) testFace(id: i + 1)],
        imageSize: const Size(480, 640),
        mirrored: true,
      );

  @override
  Future<FaceFrame> process(CameraFrame frame) async {
    processed++;
    if (error != null) throw error!;
    return results.isNotEmpty ? results.removeAt(0) : fallback;
  }

  @override
  Future<void> close() async => closed = true;
}

/// Resolves filter ids to fake local paths; can delay or fail per filter.
class FakeFilterLoader implements FilterAssetLoader {
  final failures = <String, Object>{};
  final delays = <String, Duration>{};
  final requested = <String>[];

  @override
  Future<String> assetPathFor(ArFilter filter) async {
    requested.add(filter.id);
    final delay = delays[filter.id];
    if (delay != null) await Future<void>.delayed(delay);
    final failure = failures[filter.id];
    if (failure != null) throw failure;
    return '/cache/${filter.id}.asset';
  }
}

/// An engine that "renders", so the filter and capture pipelines can be tested
/// without an AR SDK. It does NOT produce real pixels: composeCapture returns a
/// distinct path. Proves orchestration only.
class FakeRenderingEngine implements ArEngine {
  FakeRenderingEngine({this.composites = true, this.renders = true});

  bool composites;
  bool renders;
  Object? applyError;
  Object? composeError;
  Duration applyDelay = Duration.zero;
  bool returnRawFromCompose = false;

  final applied = <(ArFilter?, String?)>[];
  final composed = <String>[];
  final faces = <FaceFrame>[];

  @override
  ArCapabilities get capabilities => ArCapabilities(
        engineName: 'fake',
        faceLandmarks2d: true,
        faceMesh3d: false,
        customFilters: renders,
        rendersFilters: renders,
        compositesCapture: composites,
        multiFace: false,
      );

  @override
  Future<void> initialize() async {}

  @override
  Future<void> applyFilter(ArFilter? filter, {String? assetPath}) async {
    if (applyDelay > Duration.zero) await Future<void>.delayed(applyDelay);
    if (applyError != null) throw applyError!;
    applied.add((filter, assetPath));
  }

  @override
  Future<String> composeCapture(String photoPath) async {
    composed.add(photoPath);
    if (composeError != null) throw composeError!;
    return returnRawFromCompose ? photoPath : '$photoPath.ar.jpg';
  }

  @override
  void onFaces(FaceFrame frame) => faces.add(frame);

  @override
  Widget buildOverlay(BuildContext context) => const SizedBox.shrink();

  @override
  Future<void> dispose() async {}
}

/// In-memory catalog standing in for the FastAPI endpoints.
class FakeFilterRepository implements FilterRepository {
  List<FilterCategory> categoryList = const [];
  List<FilterSummary> filterList = const [];
  List<FilterSummary> featuredList = const [];
  Object? featuredError;
  Object? categoriesError;
  Object? filtersError;
  Duration delay = Duration.zero;
  int categoryCalls = 0;
  int filterCalls = 0;
  int invalidations = 0;
  final filterQueries = <String?>[];

  @override
  Future<List<FilterCategory>> categories({bool refresh = false}) async {
    categoryCalls++;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (categoriesError != null) throw categoriesError!;
    return categoryList;
  }

  List<FilterSummary> customList = const [];

  @override
  Future<List<FilterSummary>> customFilters({bool refresh = false}) async => customList;

  @override
  Future<List<FilterSummary>> filters({String? categoryId, bool refresh = false}) async {
    filterCalls++;
    filterQueries.add(categoryId);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (filtersError != null) throw filtersError!;
    return categoryId == null
        ? filterList
        : filterList.where((f) => f.categoryId == categoryId).toList();
  }

  @override
  Future<List<FilterSummary>> featured({bool refresh = false}) async {
    if (featuredError != null) throw featuredError!;
    return featuredList;
  }

  @override
  Future<FilterAssetAccess> assetAccess(String filterId) => throw UnimplementedError();

  @override
  void invalidate() => invalidations++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FilterCategory testCategory(String id, String name, {int order = 0, int count = 1}) => FilterCategory(
      id: id,
      name: name,
      description: null,
      sortOrder: order,
      filterCount: count,
    );

FilterSummary testSummary(String id, String name, {String category = 'c1', String? thumb}) =>
    FilterSummary(
      id: id,
      name: name,
      description: null,
      categoryId: category,
      categoryName: 'Cat',
      thumbnailUrl: thumb,
      sortOrder: 0,
      updatedAt: null,
    );

FilterSummary testSummaryIn(String id, String name, String categoryName, {String category = 'api-cat'}) =>
    FilterSummary(
      id: id,
      name: name,
      description: null,
      categoryId: category,
      categoryName: categoryName,
      thumbnailUrl: null,
      sortOrder: 0,
      updatedAt: null,
    );

class FakeGallerySaver implements GallerySaver {
  PhotoFailure? failure;
  final saved = <String>[];
  int opened = 0;

  @override
  Future<SavedPhoto> save(String path) async {
    if (failure != null) throw failure!;
    saved.add(path);
    return SavedPhoto(name: 'NewLooks_${saved.length}.jpg', album: 'New Looks');
  }

  @override
  Future<void> openGallery() async => opened++;
}

class FakePhotoProcessor implements PhotoProcessor {
  PhotoFailure? failure;
  final normalized = <(String, bool)>[];

  @override
  Future<String> normalize(String rawPath, {required bool mirror}) async {
    if (failure != null) throw failure!;
    normalized.add((rawPath, mirror));
    return '$rawPath.n.jpg';
  }
}

/// Everything the camera controller needs besides the camera and tracker, so a
/// test never touches the network, the disk cache or the real gallery.
class CameraTestRig {
  CameraTestRig({
    FakeCameraService? camera,
    FakeFaceTracker? tracker,
    this.engine,
    this.bundled = const [],
  })  : camera = camera ?? FakeCameraService(),
        tracker = tracker ?? FakeFaceTracker(),
        loader = FakeFilterLoader(),
        catalog = FakeFilterRepository(),
        saver = FakeGallerySaver(),
        processor = FakePhotoProcessor();

  final FakeCameraService camera;
  final FakeFaceTracker tracker;
  final ArEngine? engine;

  /// The filters bundled in the app. Empty by default so camera tests see only what the fake API lists.
  final List<BundledFilter> bundled;
  final FakeFilterLoader loader;
  final FakeFilterRepository catalog;
  final FakeGallerySaver saver;
  final FakePhotoProcessor processor;

  List<Override> get overrides => [
        cameraServiceProvider.overrideWith((ref) {
          ref.onDispose(camera.close);
          return camera;
        }),
        faceTrackerProvider.overrideWithValue(tracker),
        // Most camera tests are about the camera, not about drawing filters: they use the engine
        // that renders nothing unless a test brings its own.
        arEngineProvider.overrideWithValue(engine ?? const UnconfiguredArEngine()),
        bundledFiltersProvider.overrideWithValue(bundled),
        filterAssetLoaderProvider.overrideWithValue(BundledFilterAssetLoader(bundled, loader)),
        gallerySaverProvider.overrideWithValue(saver),
        photoProcessorProvider.overrideWithValue(processor),
        filterRepositoryProvider.overrideWithValue(catalog),
      ];
}
