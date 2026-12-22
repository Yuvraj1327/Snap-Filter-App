import 'dart:async';

import 'package:snap_filter_app/features/custom_ar/face_tracking/data/face_tracking_repository.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_config.dart';
import 'package:snap_filter_app/features/custom_ar/face_tracking/domain/face_tracking_models.dart';

/// An in-memory [FaceTrackingRepository]: tests push frames/events and inspect the calls. No camera, no native code.
class FakeFaceTrackingRepository implements FaceTrackingRepository {
  FaceTrackingAvailability availabilityResult = const FaceTrackingAvailability(true);
  FaceTrackingFailure? startFailure;
  Completer<void>? startGate;
  bool canSwitch = true;

  final startCalls = <({bool front, FaceTrackingConfig config})>[];
  int stopCalls = 0;
  int _invalid = 0;

  final _frames = StreamController<FaceTrackingFrame>.broadcast();
  final _events = StreamController<FaceTrackingEvent>.broadcast();

  bool get hasFrameListener => _frames.hasListener;

  void pushFrame(FaceTrackingFrame f) => _frames.add(f);

  void pushEvent(FaceTrackingEvent e) => _events.add(e);

  void markInvalid() => _invalid++;

  @override
  Future<FaceTrackingAvailability> availability() async => availabilityResult;

  @override
  Future<FaceTrackingStarted> start({required bool front, required FaceTrackingConfig config}) async {
    startCalls.add((front: front, config: config));
    final gate = startGate;
    if (gate != null) await gate.future;
    final failure = startFailure;
    if (failure != null) throw failure;
    return FaceTrackingStarted(facingFront: front, canSwitch: canSwitch, requestedDelegate: config.delegate.name);
  }

  @override
  Future<void> stop() async => stopCalls++;

  final detailCalls = <bool>[];

  @override
  Future<void> setFullDetail(bool full) async => detailCalls.add(full);

  @override
  Stream<FaceTrackingFrame> get frames => _frames.stream;

  @override
  Stream<FaceTrackingEvent> get events => _events.stream;

  @override
  int get invalidFrameCount => _invalid;
}
