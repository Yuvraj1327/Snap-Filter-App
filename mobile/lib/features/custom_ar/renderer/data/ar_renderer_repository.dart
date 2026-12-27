import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../../../../utils/app_logger.dart';
import '../domain/ar_fit_profile.dart';
import '../domain/ar_model_catalog.dart';
import '../domain/ar_transform.dart';
import '../domain/renderer_models.dart';

/// Channel names registered by the native renderer plugins (Android `FilamentRendererPlugin`, iOS `FilamentRendererPlugin.swift`).
const arRendererChannelName = 'com.newlooks.hairbeard/customar/renderer';
const arRendererEventsName = 'com.newlooks.hairbeard/customar/renderer/events';
const arRendererViewType = 'com.newlooks.hairbeard/customar_renderer_surface';

/// The only Dart code that talks to the native 3D renderer. It owns no camera: the camera and the tracking are
/// `FaceTrackingRepository`'s. Everything here is "draw this on the transparent surface".
abstract interface class ArRendererRepository {
  Future<RendererAvailability> availability();

  /// Loads a bundled model (a Flutter asset). Throws [RendererFailure]: `renderer_not_ready`, `model_missing`, `model_invalid`,
  /// `model_too_large`, `model_load_failed`, `model_load_timeout`, `superseded`.
  Future<ModelLoadResult> loadModel(ArModel model, {bool recenter = false});

  /// Loads a GLB from the app's own storage (files/ or cache/ directories only).
  Future<ModelLoadResult> loadModelFile({required String id, required String path, bool recenter = false});

  Future<void> unloadModel();
  Future<void> setVisible(bool visible);

  /// Phase 4: loads the model of [profile] into its own slot (`hair` / `beard`) and fits it to the tracked face automatically.
  /// Several slots can be on screen at once; loading a slot again replaces its model. Same errors as [loadModel].
  Future<ModelLoadResult> loadFitted(ArFitProfile profile);

  /// Removes the model of [slot] (hair / beard), or of every slot when null.
  Future<void> unloadSlot(String? slot);
  Future<void> setSlotVisible(String slot, bool visible);

  /// Development numbers (bounding boxes, fit factors, latency) as [debug] events while on.
  Future<void> setDebug(bool enabled);

  /// Saves what the camera preview shows with the 3D overlay on top as a JPEG and returns where. Throws [RendererFailure].
  ///
  /// With [background] (the path [trackStill] returned) it saves that still photo with the overlay on top instead.
  Future<CompositeResult> captureComposite({String? background});

  /// Gallery photo try-on: turns the photo at [path] upright, shrinks it, and looks for a face in it with the camera's own model
  /// (no camera is opened; nothing is uploaded). Throws [RendererFailure]: `bad_arguments`, `unsupported_sdk`, `photo_unreadable`,
  /// `tracker_failed`, `unsupported_platform`.
  Future<StillPhotoResult> trackStill(String path);

  /// Hands the face found by [trackStill] to the renderer, as a camera frame would be. Call it once the renderer is `ready`.
  /// False when there is no face to hand over.
  Future<bool> publishStill();

  /// The user/debug transform of the model, in metres.
  Future<void> setTransform(ArTransform3D transform);

  /// Pivot the model about its bounding-box centre (neutral preview) instead of its own origin.
  Future<void> setRecenter(bool recenter);

  /// The tracker's head pose, or null to clear it. See [HeadPoseInput].
  Future<void> setHeadPose(HeadPoseInput? input);

  /// Flip the overlay horizontally (the front camera preview is mirrored).
  Future<void> setMirrored(bool mirrored);

  /// Pause / resume drawing without releasing GPU resources (app in the background).
  Future<void> setActive(bool active);
  Future<void> configure({double? fovY, double? lightIntensity});

  Stream<RendererReady> get ready;
  Stream<RendererStats> get stats;
  Stream<RendererErrorEvent> get errors;
  Stream<RendererDebug> get debug;
}

/// [ArRendererRepository] over a MethodChannel + EventChannel. Both platforms use the same contract (schema 1).
class MethodChannelArRendererRepository implements ArRendererRepository {
  MethodChannelArRendererRepository({bool? supportedPlatform, Duration loadTimeout = const Duration(seconds: 45)})
      : _supported = supportedPlatform ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS)),
        _loadTimeout = loadTimeout;

  static const _channel = MethodChannel(arRendererChannelName);
  static const _eventChannel = EventChannel(arRendererEventsName);

  final bool _supported;
  final Duration _loadTimeout;
  Stream<Map<Object?, Object?>>? _raw;

  Stream<Map<Object?, Object?>> get _stream =>
      _raw ??= _eventChannel.receiveBroadcastStream().where((e) => e is Map).cast<Map<Object?, Object?>>().asBroadcastStream();

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    if (!_supported) throw const RendererFailure('unsupported_platform');
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw RendererFailure(e.code, e.message);
    }
  }

  @override
  Future<RendererAvailability> availability() async {
    if (!_supported) return RendererAvailability.unavailable;
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('availability');
      return RendererAvailability(
        map?['available'] == true,
        reason: map?['reason'] as String?,
        glEsVersion: map?['glEsVersion'] as String?,
        filamentVersion: map?['filamentVersion'] as String?,
      );
    } on Object catch (e) {
      AppLogger.error('3D renderer availability check failed', e);
      return const RendererAvailability(false, reason: 'plugin_missing');
    }
  }

  Future<ModelLoadResult> _load(Map<String, Object?> args) async {
    final Object? raw;
    try {
      raw = await _invoke<Object?>('loadModel', args).timeout(_loadTimeout);
    } on TimeoutException {
      throw const RendererFailure('model_load_timeout');
    }
    final result = ModelLoadResult.tryParse(raw);
    if (result == null) throw const RendererFailure('bad_response', 'The renderer returned an unreadable result.');
    return result;
  }

  @override
  Future<ModelLoadResult> loadModel(ArModel model, {bool recenter = false}) =>
      _load({'id': model.id, 'asset': model.assetPath, 'recenter': recenter});

  @override
  Future<ModelLoadResult> loadModelFile({required String id, required String path, bool recenter = false}) =>
      _load({'id': id, 'file': path, 'recenter': recenter});

  @override
  Future<ModelLoadResult> loadFitted(ArFitProfile profile) =>
      _load({'id': profile.id, ...profile.sourceArguments(), 'slot': profile.slot, 'fit': profile.toChannelMap()});

  @override
  Future<void> unloadSlot(String? slot) => _invoke<void>('unloadModel', {'slot': ?slot});

  @override
  Future<void> setSlotVisible(String slot, bool visible) => _invoke<void>('setVisible', {'slot': slot, 'visible': visible});

  @override
  Future<void> setDebug(bool enabled) => _invoke<void>('setDebug', {'enabled': enabled});

  @override
  Future<StillPhotoResult> trackStill(String path) async {
    final raw = await _invoke<Object?>('trackStill', {'path': path});
    final result = StillPhotoResult.tryParse(raw);
    if (result == null) throw const RendererFailure('bad_response', 'The renderer returned an unreadable photo result.');
    return result;
  }

  @override
  Future<bool> publishStill() async => (await _invoke<bool>('publishStill')) ?? false;

  @override
  Future<CompositeResult> captureComposite({String? background}) async {
    final raw = await _invoke<Object?>('captureComposite', {'background': ?background});
    final result = CompositeResult.tryParse(raw);
    if (result == null) throw const RendererFailure('bad_response', 'The renderer returned an unreadable photo result.');
    return result;
  }

  @override
  Future<void> unloadModel() => _invoke<void>('unloadModel');

  @override
  Future<void> setVisible(bool visible) => _invoke<void>('setVisible', {'visible': visible});

  @override
  Future<void> setTransform(ArTransform3D transform) => _invoke<void>('setTransform', {'matrix': transform.toMatrix()});

  @override
  Future<void> setRecenter(bool recenter) => _invoke<void>('setRecenter', {'recenter': recenter});

  @override
  Future<void> setHeadPose(HeadPoseInput? input) => _invoke<void>(
        'setHeadPose',
        input == null
            ? {'matrix': null, 'timestampMs': 0}
            : {
                // MediaPipe's own matrix in centimetres; the native side converts to metres.
                'matrix': Float64List.fromList(input.faceMatrixCm),
                'units': 'cm',
                'confidence': input.confidence,
                'timestampMs': input.timestampMs,
              },
      );

  @override
  Future<void> setMirrored(bool mirrored) => _invoke<void>('setMirrored', {'mirrored': mirrored});

  @override
  Future<void> setActive(bool active) => _invoke<void>('setActive', {'active': active});

  @override
  Future<void> configure({double? fovY, double? lightIntensity}) =>
      _invoke<void>('configure', {'fovY': ?fovY, 'lightIntensity': ?lightIntensity});

  @override
  Stream<RendererReady> get ready => _supported
      ? _stream.where((e) => e['type'] == 'ready').map(RendererReady.tryParse).where((r) => r != null).cast<RendererReady>()
      : const Stream<RendererReady>.empty();

  @override
  Stream<RendererStats> get stats => _supported
      ? _stream.where((e) => e['type'] == 'stats').map(RendererStats.tryParse).where((s) => s != null).cast<RendererStats>()
      : const Stream<RendererStats>.empty();

  @override
  Stream<RendererErrorEvent> get errors => _supported
      ? _stream.where((e) => e['type'] == 'error').map(
            (e) => RendererErrorEvent(code: (e['code'] as String?) ?? 'unknown', fatal: e['fatal'] == true, detail: e['detail'] as String?),
          )
      : const Stream<RendererErrorEvent>.empty();

  @override
  Stream<RendererDebug> get debug => _supported
      ? _stream.where((e) => e['type'] == 'debug').map(RendererDebug.tryParse).where((d) => d != null).cast<RendererDebug>()
      : const Stream<RendererDebug>.empty();
}
