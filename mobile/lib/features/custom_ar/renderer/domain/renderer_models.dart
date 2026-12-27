/// Lifecycle of the native renderer as the debug screen sees it.
enum RendererPhase {
  /// Nothing yet: the surface has not been created.
  idle,

  /// The surface exists; waiting for Filament to come up.
  starting,
  ready,

  /// This device cannot render (OpenGL ES < 3.0, unsupported platform).
  unavailable,
  error,
}

/// A failure of a renderer call. [code] is the native error code.
class RendererFailure implements Exception {
  const RendererFailure(this.code, [this.message]);

  final String code;
  final String? message;

  /// A newer request replaced this one: expected, not an error to show.
  bool get isSuperseded => code == 'superseded';

  @override
  String toString() => 'RendererFailure($code${message == null ? '' : ': $message'})';
}

/// Whether the renderer can run here.
class RendererAvailability {
  const RendererAvailability(this.available, {this.reason, this.glEsVersion, this.filamentVersion});

  static const unavailable = RendererAvailability(false, reason: 'unsupported_platform');

  final bool available;
  final String? reason;
  final String? glEsVersion;
  final String? filamentVersion;
}

/// The renderer came up (sent by the native side once Engine and SwapChain exist).
class RendererReady {
  const RendererReady({required this.backend, required this.featureLevel, required this.width, required this.height});

  final String backend;
  final String featureLevel;
  final int width;
  final int height;

  static RendererReady? tryParse(Map<Object?, Object?> e) {
    final backend = e['backend'], level = e['featureLevel'], w = e['width'], h = e['height'];
    if (backend is! String || level is! String || w is! num || h is! num) return null;
    return RendererReady(backend: backend, featureLevel: level, width: w.toInt(), height: h.toInt());
  }
}

/// One statistics window from the render thread (about once a second).
class RendererStats {
  const RendererStats({
    this.fps = 0,
    this.avgFrameMs = 0,
    this.maxFrameMs = 0,
    this.totalFrames = 0,
    this.skipped = 0,
    this.nativeHeapMb = 0,
    this.modelLoaded = false,
    this.loading = false,
    this.poseUpdates = 0,
    this.trackingToRenderMs = 0,
  });

  static const zero = RendererStats();

  /// Milliseconds from a camera frame reaching the analyser until its pose was applied on the render thread (smoothed). This
  /// excludes the camera's own sensor-to-analyser delay and the display's frame time, so the visible lag is somewhat larger.
  final double trackingToRenderMs;

  /// Frames actually drawn per second (the display refresh rate caps it).
  final double fps;

  /// CPU time per frame on the render thread: submitting the frame, NOT the GPU time.
  final double avgFrameMs;
  final double maxFrameMs;
  final int totalFrames;
  final int skipped;

  /// Total native heap of the app process (includes Filament, MediaPipe, Flutter).
  final double nativeHeapMb;
  final bool modelLoaded;
  final bool loading;
  final int poseUpdates;

  static RendererStats? tryParse(Map<Object?, Object?> e) {
    final fps = e['fps'], avg = e['avgFrameMs'], max = e['maxFrameMs'], total = e['totalFrames'];
    if (fps is! num || avg is! num || max is! num || total is! num) return null;
    if (!fps.isFinite || !avg.isFinite || !max.isFinite) return null;
    return RendererStats(
      fps: fps.toDouble(),
      avgFrameMs: avg.toDouble(),
      maxFrameMs: max.toDouble(),
      totalFrames: total.toInt(),
      skipped: (e['skipped'] as num?)?.toInt() ?? 0,
      nativeHeapMb: (e['nativeHeapMb'] as num?)?.toDouble() ?? 0,
      modelLoaded: e['modelLoaded'] == true,
      loading: e['loading'] == true,
      poseUpdates: (e['poseUpdates'] as num?)?.toInt() ?? 0,
      trackingToRenderMs: (e['trackingToRenderMs'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// A native error event (a GPU / resource error that did not fail a specific call).
class RendererErrorEvent {
  const RendererErrorEvent({required this.code, required this.fatal, this.detail});

  final String code;
  final bool fatal;
  final String? detail;
}

/// A finished model load.
class ModelLoadResult {
  const ModelLoadResult({
    required this.id,
    required this.loadMs,
    required this.readMs,
    required this.parseMs,
    required this.entities,
    required this.renderables,
    required this.center,
    required this.halfExtent,
  });

  final String id;

  /// Request to model-on-screen-ready, including the asset read, the glTF parse, the texture decode and the GPU upload.
  final double loadMs;
  final double readMs;
  final double parseMs;
  final int entities;
  final int renderables;

  /// Bounding box of the loaded model in its own units (metres).
  final List<double> center;
  final List<double> halfExtent;

  static ModelLoadResult? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], load = raw['loadMs'], read = raw['readMs'], parse = raw['parseMs'];
    final entities = raw['entities'], renderables = raw['renderables'];
    List<double>? vec(Object? v) => v is List && v.length == 3 && v.every((e) => e is num && e.isFinite) ? v.map((e) => (e as num).toDouble()).toList() : null;
    final c = vec(raw['center']), h = vec(raw['halfExtent']);
    if (id is! String || load is! num || read is! num || parse is! num || entities is! num || renderables is! num || c == null || h == null) return null;
    return ModelLoadResult(
      id: id,
      loadMs: load.toDouble(),
      readMs: read.toDouble(),
      parseMs: parse.toDouble(),
      entities: entities.toInt(),
      renderables: renderables.toInt(),
      center: c,
      halfExtent: h,
    );
  }
}

/// Development-only numbers about one fitted slot (hair or beard).
class SlotDebug {
  const SlotDebug({
    required this.slot,
    required this.id,
    required this.shown,
    this.bbox,
    this.position,
    this.yaw = 0,
    this.pitch = 0,
    this.roll = 0,
    this.sx = 1,
    this.sy = 1,
    this.sz = 1,
    this.shapeSamples = 0,
    this.jawWeight = 0,
  });

  final String slot;
  final String id;
  final bool shown;

  /// Projected bounding box of the model in normalised VIEW coordinates (left, top, right, bottom), un-mirrored.
  final List<double>? bbox;

  /// Model position in camera space, metres.
  final List<double>? position;
  final double yaw;
  final double pitch;
  final double roll;

  /// The per-user shape factors measured from the landmarks (1 = the canonical face).
  final double sx;
  final double sy;
  final double sz;
  final int shapeSamples;
  final double jawWeight;

  static SlotDebug? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final slot = raw['slot'], id = raw['id'];
    if (slot is! String || id is! String) return null;
    List<double>? list(Object? v, int n) =>
        v is List && v.length == n && v.every((e) => e is num && e.isFinite) ? [for (final e in v) (e as num).toDouble()] : null;
    double d(String k, double def) => (raw[k] as num?)?.toDouble() ?? def;
    return SlotDebug(
      slot: slot,
      id: id,
      shown: raw['shown'] == true,
      bbox: list(raw['bbox'], 4),
      position: list(raw['position'], 3),
      yaw: d('yaw', 0),
      pitch: d('pitch', 0),
      roll: d('roll', 0),
      sx: d('sx', 1),
      sy: d('sy', 1),
      sz: d('sz', 1),
      shapeSamples: (raw['shapeSamples'] as num?)?.toInt() ?? 0,
      jawWeight: d('jawWeight', 0),
    );
  }
}

/// A development snapshot of the whole fitted scene (about 10 per second while debugging is on).
class RendererDebug {
  const RendererDebug({this.slots = const [], this.trackingToRenderMs = 0, this.visibleVfov = 63, this.status = 'none', this.sampleAgeMs = -1});

  final List<SlotDebug> slots;
  final double trackingToRenderMs;

  /// Vertical field of view (degrees) of the part of the camera image the preview shows.
  final double visibleVfov;
  final String status;
  final double sampleAgeMs;

  static RendererDebug? tryParse(Map<Object?, Object?> e) {
    final raw = e['slots'];
    if (raw is! List) return null;
    return RendererDebug(
      slots: [for (final s in raw) ?SlotDebug.tryParse(s)],
      trackingToRenderMs: (e['trackingToRenderMs'] as num?)?.toDouble() ?? 0,
      visibleVfov: (e['visibleVfov'] as num?)?.toDouble() ?? 63,
      status: e['status'] as String? ?? 'none',
      sampleAgeMs: (e['sampleAgeMs'] as num?)?.toDouble() ?? -1,
    );
  }
}

/// The saved composite photo (preview + 3D overlay), still in the app's cache until the gallery has copied it.
class CompositeResult {
  const CompositeResult({required this.path, required this.width, required this.height, required this.overlayDrawn});

  final String path;
  final int width;
  final int height;

  /// The 3D overlay layer was read and drawn onto the photo. False means the photo is the plain camera image.
  final bool overlayDrawn;

  static CompositeResult? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['path'];
    final w = raw['width'], h = raw['height'];
    if (path is! String || path.isEmpty || w is! num || h is! num) return null;
    return CompositeResult(path: path, width: w.toInt(), height: h.toInt(), overlayDrawn: raw['overlayDrawn'] == true);
  }
}

/// A gallery photo prepared for the try-on: turned upright and shrunk by the native side ([path] is the copy to show), with
/// whether a face was found in it.
class StillPhotoResult {
  const StillPhotoResult({required this.path, required this.width, required this.height, required this.found});

  final String path;
  final int width;
  final int height;
  final bool found;

  double get aspect => height == 0 ? 1 : width / height;

  static StillPhotoResult? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['path'];
    final w = raw['width'], h = raw['height'];
    if (path is! String || path.isEmpty || w is! num || h is! num || w <= 0 || h <= 0) return null;
    return StillPhotoResult(path: path, width: w.toInt(), height: h.toInt(), found: raw['found'] == true);
  }
}
