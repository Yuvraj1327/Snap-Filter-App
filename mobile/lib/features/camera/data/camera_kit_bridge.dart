import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../../../utils/app_logger.dart';
import '../domain/camera_models.dart';

/// A Snap Lens from a configured Lens Group.
class SnapLens {
  const SnapLens({required this.id, required this.groupId, required this.name, this.iconUrl});

  factory SnapLens.fromMap(Map<Object?, Object?> map) => SnapLens(
        id: map['id']! as String,
        groupId: map['groupId'] as String? ?? '',
        name: (map['name'] as String?)?.trim().isNotEmpty == true ? map['name']! as String : map['id']! as String,
        iconUrl: map['iconUrl'] as String?,
      );

  final String id;
  final String groupId;
  final String name;

  /// Thumbnail Snap serves for the Lens (null when it has none).
  final String? iconUrl;
}

/// Whether Snap Camera Kit can run on this device with this build's configuration.
class CameraKitAvailability {
  const CameraKitAvailability(this.available, [this.reason]);

  static const unavailable = CameraKitAvailability(false);

  final bool available;

  /// Why not (`no_token`, `no_lens_group`, `unsupported_device`, ...); null when available.
  final String? reason;
}

/// Something the native Camera Kit session reports.
class CameraKitEvent {
  const CameraKitEvent(this.type, {this.code, this.lensId, this.fatal = false});

  /// `sessionReady`, `previewStarted`, `lensApplied`, `lensFailed` or `error`.
  final String type;
  final String? code;
  final String? lensId;

  /// The session cannot continue: the app should fall back to the 2D engine.
  final bool fatal;

  bool get isFatalError => type == 'error' && fatal;
}

/// Platform boundary of Snap Camera Kit. The only code that talks to the native side.
abstract interface class CameraKitBridge {
  Future<CameraKitAvailability> availability();

  /// Asks for camera permission and picks the camera. Throws [CameraFailure].
  Future<CameraSetup> prepare(CameraFacing facing);

  /// The Lenses of the configured Lens Groups. Needs the preview to be on screen (the session lives there).
  Future<List<SnapLens>> listLenses();

  /// Renders a Lens on the live camera; false when Camera Kit could not.
  Future<bool> applyLens(String id, String? groupId);

  Future<bool> clearLens();

  /// A JPEG of the preview with the active Lens rendered in. Throws [CameraFailure].
  Future<String> capture();

  /// Frees the camera and every Camera Kit resource. Safe to call repeatedly.
  Future<void> release();

  Stream<CameraKitEvent> get events;
}

/// The channels registered by the Android `CameraKitPlugin`.
const cameraKitChannelName = 'com.newlooks.hairbeard/camerakit';
const cameraKitEventsName = 'com.newlooks.hairbeard/camerakit/events';
const cameraKitViewType = 'com.newlooks.hairbeard/camerakit_preview';

class MethodChannelCameraKitBridge implements CameraKitBridge {
  MethodChannelCameraKitBridge({bool? supportedPlatform})
      : _supportedPlatform = supportedPlatform ?? Platform.isAndroid;

  static const _channel = MethodChannel(cameraKitChannelName);
  static const _events = EventChannel(cameraKitEventsName);

  /// Android only for now; the iOS bridge is added separately.
  final bool _supportedPlatform;

  @override
  Future<CameraKitAvailability> availability() async {
    if (!_supportedPlatform) return CameraKitAvailability.unavailable;
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('availability');
      return CameraKitAvailability(map?['available'] == true, map?['reason'] as String?);
    } on Object catch (e) {
      // Plugin missing or the call failed: Camera Kit is simply not available.
      AppLogger.error('Camera Kit availability check failed', e);
      return CameraKitAvailability.unavailable;
    }
  }

  @override
  Future<CameraSetup> prepare(CameraFacing facing) async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>(
        'prepare',
        {'front': facing == CameraFacing.front},
      );
      return CameraSetup(
        facing: map?['facing'] == 'back' ? CameraFacing.back : CameraFacing.front,
        // Camera Kit fills the viewport itself; the value only matters for the cover-fit preview.
        previewAspectRatio: 9 / 16,
        canSwitch: map?['canSwitch'] == true,
        supportsFlash: false,
      );
    } on PlatformException catch (e) {
      throw _failure(e);
    }
  }

  @override
  Future<List<SnapLens>> listLenses() async {
    try {
      final list = await _channel.invokeListMethod<Map<Object?, Object?>>('listLenses') ?? const [];
      return [for (final m in list) SnapLens.fromMap(m)];
    } on PlatformException catch (e) {
      throw _failure(e);
    }
  }

  @override
  Future<bool> applyLens(String id, String? groupId) async =>
      await _channel.invokeMethod<bool>('applyLens', {'id': id, 'groupId': groupId}) ?? false;

  @override
  Future<bool> clearLens() async => await _channel.invokeMethod<bool>('clearLens') ?? false;

  @override
  Future<String> capture() async {
    try {
      final path = await _channel.invokeMethod<String>('capture');
      if (path == null) throw const CameraFailure(CameraFailureKind.unavailable, 'The photo could not be taken. Try again.');
      return path;
    } on PlatformException catch (e) {
      throw _failure(e);
    }
  }

  @override
  Future<void> release() async {
    if (!_supportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('release');
    } on Object catch (e) {
      AppLogger.error('Camera Kit release failed', e);
    }
  }

  @override
  Stream<CameraKitEvent> get events => !_supportedPlatform
      ? const Stream<CameraKitEvent>.empty()
      : _events.receiveBroadcastStream().map((raw) {
          final map = (raw as Map<Object?, Object?>?) ?? const {};
          return CameraKitEvent(
            map['type'] as String? ?? '',
            code: map['code'] as String?,
            lensId: map['id'] as String?,
            fatal: map['fatal'] == true,
          );
        });

  CameraFailure _failure(PlatformException e) => switch (e.code) {
        'permission_denied' => const CameraFailure(
            CameraFailureKind.permissionDenied, 'Camera access was denied. Allow it to use filters.'),
        'no_camera' => const CameraFailure(CameraFailureKind.noCamera, 'No camera was found on this device.'),
        _ => () {
            AppLogger.error('Camera Kit call failed (${e.code})');
            return const CameraFailure(CameraFailureKind.unavailable, 'The camera could not be started.');
          }(),
      };
}
