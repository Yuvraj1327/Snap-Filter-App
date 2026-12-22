import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../utils/app_logger.dart';
import '../data/face_tracking_repository.dart';
import '../domain/face_tracking_config.dart';
import '../domain/face_tracking_models.dart';

/// Lifecycle phase of the tracking session.
enum TrackingPhase {
  /// Not running (never started, stopped, or in the background).
  idle,
  starting,
  running,
  permissionDenied,

  /// This device cannot run tracking (Android < 9, no camera, unsupported platform, model missing).
  unavailable,

  /// Another camera session holds the camera.
  busy,
  error,
}

class FaceTrackingState {
  const FaceTrackingState({
    this.phase = TrackingPhase.idle,
    this.frame,
    this.facingFront = true,
    this.canSwitch = false,
    this.config = const FaceTrackingConfig(),
    this.delegate,
    this.delegateFellBack = false,
    this.deliveredFps = 0,
    this.invalidFrames = 0,
    this.errorCode,
    this.unavailableReason,
  });

  final TrackingPhase phase;

  /// The newest valid frame (raw and smoothed channels). Null until the first one arrives and after a stop.
  final FaceTrackingFrame? frame;
  final bool facingFront;
  final bool canSwitch;
  final FaceTrackingConfig config;

  /// The MediaPipe delegate actually running (`cpu` / `gpu`).
  final String? delegate;
  final bool delegateFellBack;

  /// Tracking results per second that actually reached Flutter (measured here from event arrival).
  final double deliveredFps;

  /// Native events that did not match the schema (dropped).
  final int invalidFrames;
  final String? errorCode;
  final String? unavailableReason;

  bool get isRunning => phase == TrackingPhase.running;

  FaceTrackingState copyWith({
    TrackingPhase? phase,
    FaceTrackingFrame? frame,
    bool clearFrame = false,
    bool? facingFront,
    bool? canSwitch,
    FaceTrackingConfig? config,
    String? delegate,
    bool? delegateFellBack,
    double? deliveredFps,
    int? invalidFrames,
    String? errorCode,
    bool clearError = false,
    String? unavailableReason,
  }) =>
      FaceTrackingState(
        phase: phase ?? this.phase,
        frame: clearFrame ? null : (frame ?? this.frame),
        facingFront: facingFront ?? this.facingFront,
        canSwitch: canSwitch ?? this.canSwitch,
        config: config ?? this.config,
        delegate: delegate ?? this.delegate,
        delegateFellBack: delegateFellBack ?? this.delegateFellBack,
        deliveredFps: deliveredFps ?? this.deliveredFps,
        invalidFrames: invalidFrames ?? this.invalidFrames,
        errorCode: clearError ? null : (errorCode ?? this.errorCode),
        unavailableReason: unavailableReason ?? this.unavailableReason,
      );
}

/// Owns one tracking session for the screen that watches it. It never touches the camera itself: it asks the repository to
/// start/stop the native session and turns the native event stream into [FaceTrackingState].
///
/// Auto-disposed: leaving the screen always stops the native session (camera released).
class FaceTrackingController extends Notifier<FaceTrackingState> {
  late FaceTrackingRepository _repo;
  StreamSubscription<FaceTrackingFrame>? _frames;
  StreamSubscription<FaceTrackingEvent>? _events;
  bool _disposed = false;

  /// Bumped on every start/stop so late results of an older session are ignored.
  int _generation = 0;

  // Delivered-FPS window (measured on arrival in Dart).
  int _windowCount = 0;
  DateTime? _windowStart;

  /// Injectable clock (tests).
  DateTime Function() now = DateTime.now;

  @override
  FaceTrackingState build() {
    _repo = ref.watch(faceTrackingRepositoryProvider);
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      unawaited(_frames?.cancel());
      unawaited(_events?.cancel());
      // Leaving the screen must always release the camera (stop is idempotent).
      unawaited(_repo.stop());
    });
    return const FaceTrackingState();
  }

  /// Starts tracking with the current config. Safe to call again (restarts).
  Future<void> start({bool? front}) async {
    final generation = ++_generation;
    final wantFront = front ?? state.facingFront;
    await _detach();
    _windowCount = 0;
    _windowStart = null;
    state = state.copyWith(phase: TrackingPhase.starting, facingFront: wantFront, clearError: true, clearFrame: true, deliveredFps: 0);

    final availability = await _repo.availability();
    if (_stale(generation)) return;
    if (!availability.available) {
      state = state.copyWith(phase: TrackingPhase.unavailable, unavailableReason: availability.reason ?? 'unavailable');
      return;
    }
    // Subscribe before starting so the first frames are never missed.
    _frames = _repo.frames.listen(_onFrame, onError: (Object _) {});
    _events = _repo.events.listen(_onEvent, onError: (Object _) {});
    try {
      final started = await _repo.start(front: wantFront, config: state.config);
      if (_stale(generation)) {
        await _repo.stop();
        return;
      }
      state = state.copyWith(phase: TrackingPhase.running, facingFront: started.facingFront, canSwitch: started.canSwitch);
    } on FaceTrackingFailure catch (e) {
      if (_stale(generation)) return;
      await _detach();
      state = state.copyWith(
        phase: switch (e.kind) {
          FaceTrackingFailureKind.permissionDenied => TrackingPhase.permissionDenied,
          FaceTrackingFailureKind.busy => TrackingPhase.busy,
          FaceTrackingFailureKind.unsupported || FaceTrackingFailureKind.noCamera => TrackingPhase.unavailable,
          _ => TrackingPhase.error,
        },
        errorCode: e.code,
        unavailableReason: e.code,
      );
    } on Object catch (e, st) {
      AppLogger.error('Face tracking failed to start', e, st);
      if (_stale(generation)) return;
      await _detach();
      state = state.copyWith(phase: TrackingPhase.error, errorCode: 'unknown');
    }
  }

  /// Stops tracking and releases the camera. The last config is kept.
  Future<void> stop() async {
    _generation++;
    await _detach();
    await _repo.stop();
    if (_disposed) return;
    state = state.copyWith(phase: TrackingPhase.idle, clearFrame: true, deliveredFps: 0);
  }

  Future<void> switchCamera() async {
    if (!state.isRunning || !state.canSwitch) return;
    await start(front: !state.facingFront);
  }

  /// Changes the settings and restarts if tracking is running (native settings are fixed for a session).
  Future<void> updateConfig(FaceTrackingConfig config) async {
    state = state.copyWith(config: config);
    if (state.phase == TrackingPhase.running || state.phase == TrackingPhase.starting) await start();
  }

  void _onFrame(FaceTrackingFrame frame) {
    if (_disposed) return;
    final t = now();
    _windowStart ??= t;
    _windowCount++;
    var fps = state.deliveredFps;
    final elapsed = t.difference(_windowStart!).inMilliseconds;
    if (elapsed >= 1000) {
      fps = _windowCount * 1000 / elapsed;
      _windowCount = 0;
      _windowStart = t;
    }
    state = state.copyWith(frame: frame, deliveredFps: fps, invalidFrames: _repo.invalidFrameCount);
  }

  void _onEvent(FaceTrackingEvent event) {
    if (_disposed) return;
    switch (event.type) {
      case 'ready':
        state = state.copyWith(delegate: event.delegate, delegateFellBack: event.delegateFellBack);
      case 'error' when event.fatal:
        AppLogger.error('Face tracking failed (${event.code})');
        unawaited(_failFatal(event.code ?? 'unknown'));
    }
  }

  Future<void> _failFatal(String code) async {
    _generation++;
    await _detach();
    await _repo.stop();
    if (_disposed) return;
    state = state.copyWith(phase: TrackingPhase.error, errorCode: code, clearFrame: true);
  }

  Future<void> _detach() async {
    final frames = _frames;
    final events = _events;
    _frames = null;
    _events = null;
    await frames?.cancel();
    await events?.cancel();
  }

  bool _stale(int generation) => _disposed || generation != _generation;
}

final faceTrackingRepositoryProvider = Provider<FaceTrackingRepository>((ref) => MethodChannelFaceTrackingRepository());

/// The tracking session of the screen that watches it. Auto-disposed so the camera is always released.
final faceTrackingControllerProvider =
    NotifierProvider.autoDispose<FaceTrackingController, FaceTrackingState>(FaceTrackingController.new);
