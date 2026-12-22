import 'dart:math' as math;
import 'dart:typed_data';

/// A 4x4 column-major similarity matrix with a pure yaw (degrees), uniform scale and translation (cm).
List<double> yawMatrix(double yawDeg, {double scale = 1, double tx = 0, double ty = 0, double tz = -50}) {
  final a = yawDeg * math.pi / 180;
  return [
    scale * math.cos(a), 0, scale * -math.sin(a), 0, // column 0
    0, scale, 0, 0, // column 1
    scale * math.sin(a), 0, scale * math.cos(a), 0, // column 2
    tx, ty, tz, 1, // column 3
  ];
}

Float32List landmarkData({int count = 478, double x = 0.5, double y = 0.5, double z = 0.0}) {
  final d = Float32List(count * 3);
  for (var i = 0; i < count; i++) {
    d[i * 3] = x;
    d[i * 3 + 1] = y;
    d[i * 3 + 2] = z;
  }
  return d;
}

Map<String, Object?> poseMap({double yaw = 0, double pitch = 0, double roll = 0}) =>
    {'yaw': yaw, 'pitch': pitch, 'roll': roll, 'scale': 1.0, 'tx': 0.0, 'ty': 0.0, 'tz': -50.0};

Map<String, Object?> channelMap({Float32List? landmarks, List<double>? matrix, Map<String, double>? blend, Map<String, Object?>? pose}) => {
      'landmarks': landmarks,
      'blendshapes': blend ?? {'jawOpen': 0.2, 'mouthSmileLeft': 0.1},
      'matrix': matrix == null ? null : Float32List.fromList(matrix),
      'pose': pose,
    };

/// A schema-v1 `frame` event as the native side sends it.
Map<String, Object?> frameEvent({
  String status = 'tracking',
  bool faceFound = true,
  int width = 480,
  int height = 640,
  int rotation = 270,
  bool mirrored = true,
  Object? raw = 'default',
  Object? smoothed = 'default',
  int timestampMs = 1000,
  Map<String, Object?>? stats,
}) {
  final defaultChannel = channelMap(landmarks: landmarkData(), matrix: yawMatrix(0), pose: poseMap());
  return {
    'type': 'frame',
    'schema': 1,
    'timestampMs': timestampMs,
    'frameWidth': width,
    'frameHeight': height,
    'rotationDegrees': rotation,
    'mirrored': mirrored,
    'facing': mirrored ? 'front' : 'back',
    'status': status,
    'faceFound': faceFound,
    'confidence': null,
    'delegate': 'cpu',
    'raw': raw == 'default' ? (faceFound ? defaultChannel : null) : raw,
    'smoothed': smoothed == 'default' ? (status == 'lost' || status == 'searching' ? null : defaultChannel) : smoothed,
    'stats': stats ??
        {'cameraFps': 30.0, 'trackerFps': 29.0, 'inferenceMs': 12.5, 'droppedFrames': 2, 'invalidFrames': 0},
  };
}
