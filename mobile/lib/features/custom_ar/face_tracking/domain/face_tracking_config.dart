/// One One-Euro filter setting.
class SmoothingParams {
  const SmoothingParams({required this.minCutoff, required this.beta});

  /// Cut-off (Hz) at rest: lower = steadier when still.
  final double minCutoff;

  /// How fast the cut-off rises with speed: higher = less lag when moving.
  final double beta;

  Map<String, Object?> toMap() => {'minCutoff': minCutoff, 'beta': beta};

  @override
  bool operator ==(Object other) => other is SmoothingParams && other.minCutoff == minCutoff && other.beta == beta;

  @override
  int get hashCode => Object.hash(minCutoff, beta);
}

/// MediaPipe delegate preference. The GPU delegate falls back to the CPU one if it cannot be created.
enum TrackingDelegate { cpu, gpu, auto }

/// Settings for one tracking session. The defaults mirror the native defaults; the smoothing numbers are UNTUNED starting
/// points that must be tuned on a physical device.
class FaceTrackingConfig {
  const FaceTrackingConfig({
    this.delegate = TrackingDelegate.cpu,
    this.analysisLongSide = 640,
    this.minFaceDetectionConfidence = 0.5,
    this.minFacePresenceConfidence = 0.5,
    this.minTrackingConfidence = 0.5,
    this.graceMs = 250,
    this.smoothingEnabled = true,
    this.dCutoff = 1.0,
    this.landmarks = const SmoothingParams(minCutoff: 1.0, beta: 8.0),
    this.translation = const SmoothingParams(minCutoff: 1.0, beta: 0.05),
    this.rotation = const SmoothingParams(minCutoff: 1.0, beta: 3.0),
    this.scale = const SmoothingParams(minCutoff: 1.0, beta: 0.01),
    this.blendshapes = const SmoothingParams(minCutoff: 2.0, beta: 4.0),
    this.fullDetail = true,
  });

  final TrackingDelegate delegate;
  final int analysisLongSide;
  final double minFaceDetectionConfidence;
  final double minFacePresenceConfidence;
  final double minTrackingConfidence;

  /// How long a missing face keeps the last smoothed result before tracking is reset (milliseconds).
  final int graceMs;
  final bool smoothingEnabled;
  final double dCutoff;
  final SmoothingParams landmarks;
  final SmoothingParams translation;
  final SmoothingParams rotation;
  final SmoothingParams scale;
  final SmoothingParams blendshapes;

  /// Whether the Flutter events carry the landmark and blendshape arrays. The camera screen turns this off (the renderer reads
  /// them natively); the debug views need them.
  final bool fullDetail;

  FaceTrackingConfig copyWith({TrackingDelegate? delegate, bool? smoothingEnabled, int? graceMs, int? analysisLongSide, bool? fullDetail}) =>
      FaceTrackingConfig(
        delegate: delegate ?? this.delegate,
        analysisLongSide: analysisLongSide ?? this.analysisLongSide,
        minFaceDetectionConfidence: minFaceDetectionConfidence,
        minFacePresenceConfidence: minFacePresenceConfidence,
        minTrackingConfidence: minTrackingConfidence,
        graceMs: graceMs ?? this.graceMs,
        smoothingEnabled: smoothingEnabled ?? this.smoothingEnabled,
        dCutoff: dCutoff,
        landmarks: landmarks,
        translation: translation,
        rotation: rotation,
        scale: scale,
        blendshapes: blendshapes,
        fullDetail: fullDetail ?? this.fullDetail,
      );

  /// The map the native side reads (`TrackingConfig.fromMap` / Swift `TrackingConfig(map:)`).
  Map<String, Object?> toMap() => {
        'delegate': delegate.name,
        'analysisLongSide': analysisLongSide,
        'minFaceDetectionConfidence': minFaceDetectionConfidence,
        'minFacePresenceConfidence': minFacePresenceConfidence,
        'minTrackingConfidence': minTrackingConfidence,
        'graceMs': graceMs,
        'smoothingEnabled': smoothingEnabled,
        'dCutoff': dCutoff,
        'landmarks': landmarks.toMap(),
        'translation': translation.toMap(),
        'rotation': rotation.toMap(),
        'scale': scale.toMap(),
        'blendshapes': blendshapes.toMap(),
        'detail': fullDetail ? 'full' : 'status',
      };
}
