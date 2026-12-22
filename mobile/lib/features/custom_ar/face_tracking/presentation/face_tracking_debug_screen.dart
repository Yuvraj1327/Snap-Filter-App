import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../application/face_tracking_controller.dart';
import '../domain/face_tracking_config.dart';
import '../domain/face_tracking_models.dart';
import 'face_tracking_painter.dart';
import 'face_tracking_preview.dart';

/// DEVELOPMENT ONLY. A full-screen view of the on-device face tracking: the live camera with MediaPipe's landmarks drawn on
/// it, plus the numbers needed to judge whether tracking is reliable before any 3D model is attached.
///
/// It is registered only in builds made with `--dart-define=FACE_TRACKING_DEBUG=true` (see `face_tracking_debug_flag.dart`)
/// and is not reachable from the production camera UI. Text is English only on purpose (developer tool, not localised).
class FaceTrackingDebugScreen extends ConsumerStatefulWidget {
  const FaceTrackingDebugScreen({super.key});

  @override
  ConsumerState<FaceTrackingDebugScreen> createState() => _FaceTrackingDebugScreenState();
}

class _FaceTrackingDebugScreenState extends ConsumerState<FaceTrackingDebugScreen> with WidgetsBindingObserver {
  bool _showSmoothed = true;
  bool _showPanel = true;
  FaceOverlayOptions _options = const FaceOverlayOptions();
  bool _wasRunning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(faceTrackingControllerProvider.notifier).start();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = ref.read(faceTrackingControllerProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        // A real background transition releases the camera; `inactive` (permission dialog, overlays) does not.
        // Both `hidden` and `paused` arrive for one background transition: only ever raise the flag, so the second event
        // (after the first stop already finished) cannot cancel the restart on resume.
        if (ref.read(faceTrackingControllerProvider).phase == TrackingPhase.running) _wasRunning = true;
        controller.stop();
      case AppLifecycleState.resumed:
        if (_wasRunning) {
          _wasRunning = false;
          controller.start();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(faceTrackingControllerProvider);
    final controller = ref.read(faceTrackingControllerProvider.notifier);
    final frame = state.frame;
    final channel = frame == null ? null : (_showSmoothed ? frame.smoothed : frame.raw);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (state.phase == TrackingPhase.running) const FaceTrackingPreview(),
          if (state.phase == TrackingPhase.running && frame != null && channel != null && frame.faceVisible)
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: FaceTrackingPainter(frame: frame, channel: channel, options: _options),
                  size: Size.infinite,
                ),
              ),
            ),
          if (state.phase != TrackingPhase.running) Center(child: _PhaseMessage(state: state, onRetry: controller.start)),
          SafeArea(
            child: Column(
              children: [
                _TopBar(
                  state: state,
                  onClose: () => context.pop(),
                  onSwitch: controller.switchCamera,
                  onTogglePanel: () => setState(() => _showPanel = !_showPanel),
                ),
                if (_showPanel) _InfoPanel(state: state, showSmoothed: _showSmoothed),
                const Spacer(),
                _Controls(
                  state: state,
                  showSmoothed: _showSmoothed,
                  options: _options,
                  onSmoothedChanged: (v) => setState(() => _showSmoothed = v),
                  onOptions: (o) => setState(() => _options = o),
                  onConfig: controller.updateConfig,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhaseMessage extends StatelessWidget {
  const _PhaseMessage({required this.state, required this.onRetry});

  final FaceTrackingState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final (text, retry) = switch (state.phase) {
      TrackingPhase.idle => ('Tracking stopped', true),
      TrackingPhase.starting => ('Starting face tracking...', false),
      TrackingPhase.permissionDenied => ('Camera permission was denied.', true),
      TrackingPhase.unavailable => ('Face tracking is not available here (${state.unavailableReason ?? 'unknown'}).', false),
      TrackingPhase.busy => ('Another camera session is active.', true),
      TrackingPhase.error => ('Face tracking failed (${state.errorCode ?? 'unknown'}).', true),
      TrackingPhase.running => ('', false),
    };
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.phase == TrackingPhase.starting) const CircularProgressIndicator(color: Colors.white),
          const SizedBox(height: 12),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 16), textAlign: TextAlign.center),
          if (retry) TextButton(onPressed: onRetry, child: const Text('Start')),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.state, required this.onClose, required this.onSwitch, required this.onTogglePanel});

  final FaceTrackingState state;
  final VoidCallback onClose;
  final VoidCallback onSwitch;
  final VoidCallback onTogglePanel;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            IconButton(key: const Key('ft-close'), onPressed: onClose, icon: const Icon(Icons.close, color: Colors.white)),
            const Expanded(
              child: Center(child: Text('FACE TRACKING (DEV)', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold))),
            ),
            IconButton(onPressed: onTogglePanel, icon: const Icon(Icons.info_outline, color: Colors.white)),
            if (state.canSwitch)
              IconButton(key: const Key('ft-switch'), onPressed: onSwitch, icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white)),
          ],
        ),
      );
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.state, required this.showSmoothed});

  final FaceTrackingState state;
  final bool showSmoothed;

  @override
  Widget build(BuildContext context) {
    final f = state.frame;
    final channel = f == null ? null : (showSmoothed ? f.smoothed : f.raw);
    var pose = channel?.pose;
    // Show the pose the way the user sees it on a mirrored (front camera) preview.
    if (pose != null && f!.mirrored) pose = pose.mirroredForDisplay();
    final stats = f?.stats ?? TrackingStats.zero;
    String fixed(double v) => v.toStringAsFixed(1);
    final lines = <String>[
      'status: ${f?.status.name ?? '-'}   face found: ${f?.faceFound ?? false}',
      'camera ${fixed(stats.cameraFps)} fps  tracker ${fixed(stats.trackerFps)} fps  delivered ${fixed(state.deliveredFps)} fps',
      'latency (frame to result): ${fixed(stats.inferenceMs)} ms   dropped ${stats.droppedFrames}  invalid ${state.invalidFrames + stats.invalidFrames}',
      'delegate: ${state.delegate ?? '-'}${state.delegateFellBack ? ' (GPU unavailable, fell back to CPU)' : ''}',
      if (f != null) 'image ${f.width}x${f.height}  rotation ${f.rotationDegrees}  mirrored ${f.mirrored}  ${f.facingFront ? 'front' : 'back'}',
      if (pose != null)
        'pose (${showSmoothed ? 'smoothed' : 'raw'}, as displayed): yaw ${fixed(pose.yaw)}  pitch ${fixed(pose.pitch)}  roll ${fixed(pose.roll)}'
      else
        'pose: -',
      if (pose != null) 'scale ${pose.scale.toStringAsFixed(2)}  t(cm) ${fixed(pose.tx)}, ${fixed(pose.ty)}, ${fixed(pose.tz)}',
      if (channel?.blendshapes != null) 'jawOpen ${(channel!.blendshapes!['jawOpen'] ?? 0).toStringAsFixed(2)}  smile ${(((channel.blendshapes!['mouthSmileLeft'] ?? 0) + (channel.blendshapes!['mouthSmileRight'] ?? 0)) / 2).toStringAsFixed(2)}  blinkL ${(channel.blendshapes!['eyeBlinkLeft'] ?? 0).toStringAsFixed(2)}',
      'landmarks: ${channel?.landmarkCount ?? 0}   blendshapes: ${channel?.blendshapes?.length ?? 0}',
    ];
    return Container(
      key: const Key('ft-panel'),
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final l in lines) Text(l, style: const TextStyle(color: Colors.white, fontSize: 11, fontFamily: 'monospace'))],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.state,
    required this.showSmoothed,
    required this.options,
    required this.onSmoothedChanged,
    required this.onOptions,
    required this.onConfig,
  });

  final FaceTrackingState state;
  final bool showSmoothed;
  final FaceOverlayOptions options;
  final ValueChanged<bool> onSmoothedChanged;
  final ValueChanged<FaceOverlayOptions> onOptions;
  final ValueChanged<FaceTrackingConfig> onConfig;

  @override
  Widget build(BuildContext context) {
    FilterChip chip(String label, bool value, ValueChanged<bool> onChanged, {Key? key}) => FilterChip(
          key: key,
          label: Text(label, style: const TextStyle(fontSize: 11)),
          selected: value,
          onSelected: onChanged,
          visualDensity: VisualDensity.compact,
        );
    final c = state.config;
    return Container(
      color: Colors.black.withValues(alpha: 0.55),
      padding: const EdgeInsets.all(8),
      child: Wrap(
        spacing: 6,
        runSpacing: 0,
        children: [
          chip('smoothed view', showSmoothed, onSmoothedChanged, key: const Key('ft-smoothed-view')),
          chip('points', options.points, (v) => onOptions(FaceOverlayOptions(points: v, outline: options.outline, features: options.features, jawAndCheeks: options.jawAndCheeks, axes: options.axes))),
          chip('outline', options.outline, (v) => onOptions(FaceOverlayOptions(points: options.points, outline: v, features: options.features, jawAndCheeks: options.jawAndCheeks, axes: options.axes))),
          chip('features', options.features, (v) => onOptions(FaceOverlayOptions(points: options.points, outline: options.outline, features: v, jawAndCheeks: options.jawAndCheeks, axes: options.axes))),
          chip('jaw/cheeks', options.jawAndCheeks, (v) => onOptions(FaceOverlayOptions(points: options.points, outline: options.outline, features: options.features, jawAndCheeks: v, axes: options.axes))),
          chip('axes', options.axes, (v) => onOptions(FaceOverlayOptions(points: options.points, outline: options.outline, features: options.features, jawAndCheeks: options.jawAndCheeks, axes: v))),
          chip('smoothing on', c.smoothingEnabled, (v) => onConfig(c.copyWith(smoothingEnabled: v)), key: const Key('ft-smoothing')),
          chip('GPU delegate', c.delegate != TrackingDelegate.cpu, (v) => onConfig(c.copyWith(delegate: v ? TrackingDelegate.gpu : TrackingDelegate.cpu)), key: const Key('ft-gpu')),
        ],
      ),
    );
  }
}
