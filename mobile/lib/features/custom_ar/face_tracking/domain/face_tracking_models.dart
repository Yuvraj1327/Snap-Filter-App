import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

/// Raised when native tracking data does not match the documented schema (see `docs/MEDIAPIPE_FACE_TRACKING.md`).
/// A frame that fails to parse is dropped; it is never repaired or filled with made-up numbers.
class FaceTrackingFormatException implements Exception {
  const FaceTrackingFormatException(this.message);

  final String message;

  @override
  String toString() => 'FaceTrackingFormatException: $message';
}

/// Tracking state of one frame, decided natively (grace period included).
enum TrackingStatus {
  /// No face seen since tracking started.
  searching,

  /// A face is in this frame.
  tracking,

  /// No face in this frame, but still inside the grace period: [FaceTrackingFrame.smoothed] keeps the last result.
  held,

  /// The face has been gone longer than the grace period; nothing is reported until it returns.
  lost;

  static TrackingStatus parse(Object? value) => switch (value) {
        'searching' => TrackingStatus.searching,
        'tracking' => TrackingStatus.tracking,
        'held' => TrackingStatus.held,
        'lost' => TrackingStatus.lost,
        _ => throw FaceTrackingFormatException('unknown status: $value'),
      };
}

/// One facial landmark. [x] and [y] are normalised (0..1) over the UPRIGHT, UN-MIRRORED analysed image; [z] is MediaPipe's
/// relative depth (smaller = closer to the camera), on roughly the same scale as [x].
class FaceLandmark {
  const FaceLandmark(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  /// Position in pixels of an image of [size] (the frame's own width/height).
  Offset toPixels(Size size) => Offset(x * size.width, y * size.height);

  @override
  bool operator ==(Object other) => other is FaceLandmark && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'FaceLandmark($x, $y, $z)';
}

/// A head pose in camera space of the un-mirrored image. Angles are degrees.
///
/// Conventions (MediaPipe face geometry, right-handed, camera looks down -Z): [yaw] is positive when the nose turns towards the
/// image's right, [pitch] positive when the face looks up, [roll] positive when the head tilts counter-clockwise in the
/// un-mirrored image. [scale] is the uniform scale of the canonical face; [tx]/[ty]/[tz] are centimetres. Sign conventions
/// are unit-tested against synthetic rotations only, NOT yet validated against a real face on a device.
class FacePose {
  const FacePose({
    required this.yaw,
    required this.pitch,
    required this.roll,
    required this.scale,
    required this.tx,
    required this.ty,
    required this.tz,
  });

  factory FacePose.fromMap(Map<Object?, Object?> map) {
    double n(String key) {
      final v = map[key];
      if (v is! num || !v.isFinite) throw FaceTrackingFormatException('pose.$key is not a finite number');
      return v.toDouble();
    }

    return FacePose(
      yaw: n('yaw'),
      pitch: n('pitch'),
      roll: n('roll'),
      scale: n('scale'),
      tx: n('tx'),
      ty: n('ty'),
      tz: n('tz'),
    );
  }

  final double yaw;
  final double pitch;
  final double roll;
  final double scale;
  final double tx;
  final double ty;
  final double tz;

  /// The pose as the user sees it on a mirrored (front camera) preview: left/right and the tilt direction swap.
  /// Pitch, scale and depth are unchanged. Applying it twice gives the original pose.
  FacePose mirroredForDisplay() => FacePose(yaw: -yaw, pitch: pitch, roll: -roll, scale: scale, tx: -tx, ty: ty, tz: tz);

  @override
  String toString() =>
      'FacePose(yaw ${yaw.toStringAsFixed(1)}, pitch ${pitch.toStringAsFixed(1)}, roll ${roll.toStringAsFixed(1)})';
}

/// One channel of a frame: either the RAW MediaPipe output or the SMOOTHED output. Both have the same shape.
class FaceChannel {
  const FaceChannel({this.landmarkData, this.blendshapes, this.matrix, this.pose});

  /// Interleaved x, y, z per landmark (478 with the bundled model: 468 face points + 10 iris points).
  final Float32List? landmarkData;

  /// Expression scores 0..1 by name (e.g. `jawOpen`); 52 with the bundled model.
  final Map<String, double>? blendshapes;

  /// 4x4 facial transformation matrix, COLUMN-MAJOR (OpenGL/Filament layout): canonical face (cm) -> camera space.
  /// Contains uniform scale, rotation and translation only. Null when the matrix was missing or invalid.
  final Float64List? matrix;

  final FacePose? pose;

  int get landmarkCount => (landmarkData?.length ?? 0) ~/ 3;

  /// Landmark [index] (0-based), or null when out of range / not present.
  FaceLandmark? landmark(int index) {
    final d = landmarkData;
    if (d == null || index < 0 || index >= landmarkCount) return null;
    return FaceLandmark(d[index * 3], d[index * 3 + 1], d[index * 3 + 2]);
  }

  /// All landmarks. Allocates one object per point: prefer [landmark] or [landmarkData] in per-frame code.
  List<FaceLandmark> get landmarks => [for (var i = 0; i < landmarkCount; i++) landmark(i)!];

  static FaceChannel? parse(Object? value) {
    if (value == null) return null;
    if (value is! Map) throw const FaceTrackingFormatException('channel is not a map');
    Float32List? lm;
    final rawLm = value['landmarks'];
    if (rawLm != null) {
      lm = _floats(rawLm, 'landmarks');
      if (lm.isEmpty || lm.length % 3 != 0) throw const FaceTrackingFormatException('landmarks length is not a multiple of 3');
      for (final v in lm) {
        if (!v.isFinite) throw const FaceTrackingFormatException('landmarks contain a non-finite value');
      }
    }
    Float64List? matrix;
    final rawMatrix = value['matrix'];
    if (rawMatrix != null) {
      final f = _floats(rawMatrix, 'matrix');
      if (f.length != 16) throw FaceTrackingFormatException('matrix has ${f.length} values, expected 16');
      for (final v in f) {
        if (!v.isFinite) throw const FaceTrackingFormatException('matrix contains a non-finite value');
      }
      matrix = Float64List.fromList(f);
    }
    Map<String, double>? blend;
    final rawBlend = value['blendshapes'];
    if (rawBlend != null) {
      if (rawBlend is! Map) throw const FaceTrackingFormatException('blendshapes is not a map');
      blend = {};
      rawBlend.forEach((k, v) {
        if (k is! String || v is! num || !v.isFinite) throw const FaceTrackingFormatException('invalid blendshape entry');
        blend![k] = v.toDouble();
      });
    }
    final rawPose = value['pose'];
    return FaceChannel(
      landmarkData: lm,
      blendshapes: blend,
      matrix: matrix,
      pose: rawPose == null
          ? null
          : (rawPose is Map ? FacePose.fromMap(rawPose) : throw const FaceTrackingFormatException('pose is not a map')),
    );
  }

  static Float32List _floats(Object value, String name) {
    if (value is Float32List) return value;
    if (value is List) {
      return Float32List.fromList([
        for (final v in value) v is num ? v.toDouble() : throw FaceTrackingFormatException('$name has a non-number'),
      ]);
    }
    throw FaceTrackingFormatException('$name is not a float list');
  }
}

/// Measured by the native side for the debug view. Nothing here is estimated in Dart.
class TrackingStats {
  const TrackingStats({
    required this.cameraFps,
    required this.trackerFps,
    required this.inferenceMs,
    required this.droppedFrames,
    required this.invalidFrames,
  });

  static const zero = TrackingStats(cameraFps: 0, trackerFps: 0, inferenceMs: 0, droppedFrames: 0, invalidFrames: 0);

  factory TrackingStats.fromMap(Object? value) {
    if (value is! Map) throw const FaceTrackingFormatException('stats is not a map');
    double n(String k) => value[k] is num ? (value[k] as num).toDouble() : 0;
    return TrackingStats(
      cameraFps: n('cameraFps'),
      trackerFps: n('trackerFps'),
      inferenceMs: n('inferenceMs'),
      droppedFrames: n('droppedFrames').toInt(),
      invalidFrames: n('invalidFrames').toInt(),
    );
  }

  /// Frames per second the camera delivered to the analyser.
  final double cameraFps;

  /// Frames per second MediaPipe finished.
  final double trackerFps;

  /// Frame arrival to MediaPipe result, milliseconds (processing only: excludes camera and Flutter delivery).
  final double inferenceMs;

  /// Frames skipped because the tracker was still busy.
  final int droppedFrames;

  /// Frames whose numbers were unusable (non-finite) and were treated as "no face".
  final int invalidFrames;
}

/// One analysed camera frame. RAW and SMOOTHED output are kept apart on purpose.
class FaceTrackingFrame {
  const FaceTrackingFrame({
    required this.timestampMs,
    required this.width,
    required this.height,
    required this.rotationDegrees,
    required this.mirrored,
    required this.facingFront,
    required this.status,
    required this.faceFound,
    required this.delegate,
    required this.stats,
    this.confidence,
    this.raw,
    this.smoothed,
  });

  /// The documented schema version this parser understands.
  static const schemaVersion = 1;

  /// Parses one `frame` event. Throws [FaceTrackingFormatException] when it does not match the schema.
  factory FaceTrackingFrame.fromMap(Object? event) {
    if (event is! Map) throw const FaceTrackingFormatException('frame is not a map');
    if (event['type'] != 'frame') throw FaceTrackingFormatException('not a frame event: ${event['type']}');
    if (event['schema'] != schemaVersion) throw FaceTrackingFormatException('unsupported schema ${event['schema']}');
    int i(String k) {
      final v = event[k];
      if (v is! num || !v.isFinite) throw FaceTrackingFormatException('$k is not a number');
      return v.toInt();
    }

    final width = i('frameWidth');
    final height = i('frameHeight');
    if (width <= 0 || height <= 0) throw const FaceTrackingFormatException('frame size must be positive');
    final rotation = i('rotationDegrees');
    if (rotation < 0 || rotation >= 360 || rotation % 90 != 0) {
      throw FaceTrackingFormatException('rotationDegrees must be 0, 90, 180 or 270, got $rotation');
    }
    final mirrored = event['mirrored'];
    final found = event['faceFound'];
    if (mirrored is! bool || found is! bool) throw const FaceTrackingFormatException('mirrored / faceFound must be booleans');
    final conf = event['confidence'];
    if (conf != null && (conf is! num || !conf.isFinite)) throw const FaceTrackingFormatException('confidence is not a number');
    final status = TrackingStatus.parse(event['status']);
    final raw = FaceChannel.parse(event['raw']);
    final smoothed = FaceChannel.parse(event['smoothed']);
    final statusOnly = event['detail'] == 'status';
    if (found && !statusOnly && raw?.landmarkData == null) throw const FaceTrackingFormatException('a found face has no raw landmarks');
    if (found && status != TrackingStatus.tracking) throw const FaceTrackingFormatException('a found face must be in status tracking');
    return FaceTrackingFrame(
      timestampMs: i('timestampMs'),
      width: width,
      height: height,
      rotationDegrees: rotation,
      mirrored: mirrored,
      facingFront: event['facing'] == 'front',
      status: status,
      faceFound: found,
      delegate: (event['delegate'] as String?) ?? 'cpu',
      stats: TrackingStats.fromMap(event['stats']),
      confidence: (conf as num?)?.toDouble(),
      raw: raw,
      smoothed: smoothed,
    );
  }

  /// Like [FaceTrackingFrame.fromMap] but returns null for an invalid frame instead of throwing.
  static FaceTrackingFrame? tryParse(Object? event) {
    try {
      return FaceTrackingFrame.fromMap(event);
    } on FaceTrackingFormatException {
      return null;
    }
  }

  /// Sensor timestamp of the analysed camera frame, milliseconds (monotonic, NOT wall-clock time).
  final int timestampMs;

  /// Size of the analysed image AFTER rotation to upright: the space the normalised landmarks refer to.
  final int width;
  final int height;

  /// Clockwise rotation that was applied to the sensor image to make it upright.
  final int rotationDegrees;

  /// True for the front camera: the preview is mirrored, the numbers are NOT. Flip x for display.
  final bool mirrored;
  final bool facingFront;

  final TrackingStatus status;

  /// A face was detected in THIS frame.
  final bool faceFound;

  /// `cpu` or `gpu`: the MediaPipe delegate that produced this frame.
  final String delegate;

  /// MediaPipe's Face Landmarker returns no per-face confidence in its result, so this is null (never a made-up value).
  final double? confidence;

  final TrackingStats stats;
  final FaceChannel? raw;
  final FaceChannel? smoothed;

  Size get imageSize => Size(width.toDouble(), height.toDouble());

  /// Visibility as the UI should treat it: a face is "visible" while tracked or held inside the grace period.
  bool get faceVisible => status == TrackingStatus.tracking || status == TrackingStatus.held;
}
