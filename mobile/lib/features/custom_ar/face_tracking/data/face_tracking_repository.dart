import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../../../../utils/app_logger.dart';
import '../domain/face_tracking_config.dart';
import '../domain/face_tracking_models.dart';

/// Channel names registered by the native `FaceTrackingPlugin` (Android) / `FaceTrackingPlugin.swift` (iOS).
const faceTrackingChannelName = 'com.newlooks.hairbeard/customar/tracking';
const faceTrackingEventsName = 'com.newlooks.hairbeard/customar/tracking/events';
const faceTrackingViewType = 'com.newlooks.hairbeard/customar_tracking_preview';

/// Whether on-device face tracking can run here.
class FaceTrackingAvailability {
  const FaceTrackingAvailability(this.available, [this.reason]);

  static const unavailable = FaceTrackingAvailability(false, 'unsupported_platform');

  final bool available;

  /// Why not: `unsupported_platform`, `unsupported_sdk`, `no_camera`, `no_activity`, `model_missing`...
  final String? reason;
}

/// What the native side reports once tracking is running.
class FaceTrackingStarted {
  const FaceTrackingStarted({required this.facingFront, required this.canSwitch, required this.requestedDelegate});

  final bool facingFront;
  final bool canSwitch;
  final String requestedDelegate;
}

enum FaceTrackingFailureKind { permissionDenied, noCamera, busy, unsupported, modelFailed, cameraFailed, unknown }

/// Failure starting or running tracking. [code] is the native error code.
class FaceTrackingFailure implements Exception {
  const FaceTrackingFailure(this.kind, this.code);

  final FaceTrackingFailureKind kind;
  final String code;

  static FaceTrackingFailure fromCode(String code) => FaceTrackingFailure(
        switch (code) {
          'permission_denied' => FaceTrackingFailureKind.permissionDenied,
          'no_camera' => FaceTrackingFailureKind.noCamera,
          'session_busy' => FaceTrackingFailureKind.busy,
          'unsupported_sdk' || 'unsupported_platform' || 'unsupported_ios' => FaceTrackingFailureKind.unsupported,
          'model_failed' => FaceTrackingFailureKind.modelFailed,
          'camera_failed' || 'no_lifecycle_owner' => FaceTrackingFailureKind.cameraFailed,
          _ => FaceTrackingFailureKind.unknown,
        },
        code,
      );

  @override
  String toString() => 'FaceTrackingFailure($kind, $code)';
}

/// A non-frame event from the native session.
class FaceTrackingEvent {
  const FaceTrackingEvent(this.type, {this.code, this.fatal = false, this.delegate, this.delegateFellBack = false});

  /// `ready` or `error`.
  final String type;
  final String? code;
  final bool fatal;

  /// For `ready`: the delegate actually running (`cpu` / `gpu`).
  final String? delegate;
  final bool delegateFellBack;
}

/// The only Dart code that talks to the native tracking sessions. The camera is opened and closed natively; frames are never
/// handed to Dart (only tracking results), so there is no second camera and no per-frame image copy across the channel.
abstract interface class FaceTrackingRepository {
  Future<FaceTrackingAvailability> availability();

  /// Asks for camera permission, opens the camera and starts tracking. Throws [FaceTrackingFailure].
  Future<FaceTrackingStarted> start({required bool front, required FaceTrackingConfig config});

  /// Frees the camera, the model and every native thread. Safe to call repeatedly.
  Future<void> stop();

  /// Switches the landmark / blendshape arrays in the events on or off while running (debug views need them).
  Future<void> setFullDetail(bool full);

  /// Valid tracking frames (invalid ones are dropped and counted in [invalidFrameCount]).
  Stream<FaceTrackingFrame> get frames;

  /// `ready` and `error` events.
  Stream<FaceTrackingEvent> get events;

  /// How many native events did not match the schema since this repository was created.
  int get invalidFrameCount;
}

/// [FaceTrackingRepository] over a MethodChannel + EventChannel. Both platforms use the same contract.
class MethodChannelFaceTrackingRepository implements FaceTrackingRepository {
  MethodChannelFaceTrackingRepository({bool? supportedPlatform})
      : _supported = supportedPlatform ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  static const _channel = MethodChannel(faceTrackingChannelName);
  static const _eventChannel = EventChannel(faceTrackingEventsName);

  final bool _supported;
  int _invalid = 0;
  Stream<dynamic>? _raw;

  /// One shared native subscription; frames and events are filtered from it.
  Stream<dynamic> get _stream => _raw ??= _eventChannel.receiveBroadcastStream().asBroadcastStream();

  @override
  int get invalidFrameCount => _invalid;

  @override
  Future<FaceTrackingAvailability> availability() async {
    if (!_supported) return FaceTrackingAvailability.unavailable;
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('availability');
      return FaceTrackingAvailability(map?['available'] == true, map?['reason'] as String?);
    } on Object catch (e) {
      AppLogger.error('Face tracking availability check failed', e);
      return const FaceTrackingAvailability(false, 'plugin_missing');
    }
  }

  @override
  Future<FaceTrackingStarted> start({required bool front, required FaceTrackingConfig config}) async {
    if (!_supported) throw FaceTrackingFailure.fromCode('unsupported_platform');
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('start', {'front': front, 'config': config.toMap()});
      return FaceTrackingStarted(
        facingFront: map?['facing'] != 'back',
        canSwitch: map?['canSwitch'] == true,
        requestedDelegate: (map?['requestedDelegate'] as String?) ?? config.delegate.name,
      );
    } on PlatformException catch (e) {
      throw FaceTrackingFailure.fromCode(e.code);
    }
  }

  @override
  Future<void> stop() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } on Object catch (e) {
      AppLogger.error('Face tracking stop failed', e);
    }
  }

  @override
  Future<void> setFullDetail(bool full) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('setDetail', {'full': full});
    } on Object catch (e) {
      AppLogger.error('Face tracking setDetail failed', e);
    }
  }

  @override
  Stream<FaceTrackingFrame> get frames => _supported
      ? _stream.where((e) => e is Map && e['type'] == 'frame').map<FaceTrackingFrame?>((e) {
          final frame = FaceTrackingFrame.tryParse(e);
          if (frame == null) _invalid++;
          return frame;
        }).where((f) => f != null).cast<FaceTrackingFrame>()
      : const Stream<FaceTrackingFrame>.empty();

  @override
  Stream<FaceTrackingEvent> get events => _supported
      ? _stream.where((e) => e is Map && e['type'] != 'frame').map((raw) {
          final map = raw as Map;
          return FaceTrackingEvent(
            map['type'] as String? ?? '',
            code: map['code'] as String?,
            fatal: map['fatal'] == true,
            delegate: map['delegate'] as String?,
            delegateFellBack: map['delegateFellBack'] == true,
          );
        })
      : const Stream<FaceTrackingEvent>.empty();
}
