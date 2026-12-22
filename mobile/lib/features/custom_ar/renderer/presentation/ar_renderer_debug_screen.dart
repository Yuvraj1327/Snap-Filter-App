import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../face_tracking/application/face_tracking_controller.dart';
import '../../face_tracking/domain/face_tracking_models.dart';
import '../../face_tracking/presentation/face_tracking_preview.dart';
import '../application/ar_renderer_controller.dart';
import '../domain/ar_model_catalog.dart';
import '../domain/ar_transform.dart';
import '../domain/renderer_models.dart';
import 'ar_renderer_surface.dart';

/// DEVELOPMENT ONLY. A technical validation screen for the Filament renderer: load each of the ten GLB models, switch between
/// them, show/hide, move/rotate/scale, and read the FPS, load time, GPU/resource errors and what each GLB contains.
///
/// Two modes: NEUTRAL (a dark background, no camera: the model is viewed on its own) and CAMERA (the existing phase-2 camera
/// session shows the live preview and the 3D surface is stacked above it; this screen opens NO camera of its own).
///
/// Registered only in builds made with `--dart-define=AR_RENDERER_DEBUG=true`; not in the production camera UI and not in
/// the Admin Panel. Text is English only on purpose (developer tool).
class ArRendererDebugScreen extends ConsumerStatefulWidget {
  const ArRendererDebugScreen({super.key});

  @override
  ConsumerState<ArRendererDebugScreen> createState() => _ArRendererDebugScreenState();
}

class _ArRendererDebugScreenState extends ConsumerState<ArRendererDebugScreen> with WidgetsBindingObserver {
  bool _cameraMode = false;
  bool _showPanel = true;
  bool _wasCameraRunning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final renderer = ref.read(arRendererControllerProvider.notifier);
    final tracking = ref.read(faceTrackingControllerProvider.notifier);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        // Release the camera and stop drawing while in the background; GPU resources stay allocated (cheap to resume).
        // `hidden` and `paused` both arrive: only ever raise the flag (see the face-tracking screen).
        if (ref.read(faceTrackingControllerProvider).phase == TrackingPhase.running) _wasCameraRunning = true;
        tracking.stop();
        renderer.setActive(false);
      case AppLifecycleState.resumed:
        renderer.setActive(true);
        if (_wasCameraRunning) {
          _wasCameraRunning = false;
          tracking.start();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _setCameraMode(bool on) async {
    final tracking = ref.read(faceTrackingControllerProvider.notifier);
    setState(() => _cameraMode = on);
    if (on) {
      await tracking.start();
    } else {
      await tracking.stop();
      await ref.read(arRendererControllerProvider.notifier).setFollowHeadPose(false);
      await ref.read(arRendererControllerProvider.notifier).setMirrored(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Forward the real tracker output to the renderer (mirroring always; the head pose only when following is switched on).
    ref.listen<FaceTrackingFrame?>(faceTrackingControllerProvider.select((s) => s.frame), (prev, next) {
      if (!_cameraMode || next == null) return;
      final renderer = ref.read(arRendererControllerProvider.notifier);
      if (prev == null || prev.mirrored != next.mirrored) renderer.setMirrored(next.mirrored);
      renderer.feedHeadPose(HeadPoseInput.fromFrame(next));
    });

    final state = ref.watch(arRendererControllerProvider);
    final controller = ref.read(arRendererControllerProvider.notifier);
    final tracking = ref.watch(faceTrackingControllerProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF14161B),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Neutral mode: a mid-grey studio backdrop (the models are dark; a black one would hide them).
          if (!_cameraMode)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB8BEC8), Color(0xFF8A92A0)]),
              ),
            ),
          if (_cameraMode && tracking.phase == TrackingPhase.running) const FaceTrackingPreview(),
          // The transparent 3D surface, above the preview.
          const ArRendererSurface(),
          if (state.phase == RendererPhase.unavailable)
            Center(child: Text('3D rendering is not available here (${state.unavailableReason ?? 'unknown'}).', style: const TextStyle(color: Colors.white)))
          else if (state.phase != RendererPhase.ready)
            const Center(child: CircularProgressIndicator(color: Colors.white)),
          SafeArea(
            child: Column(
              children: [
                _TopBar(
                  cameraMode: _cameraMode,
                  canSwitch: tracking.canSwitch && _cameraMode,
                  onClose: () => context.pop(),
                  onCameraMode: _setCameraMode,
                  onSwitchCamera: ref.read(faceTrackingControllerProvider.notifier).switchCamera,
                  onTogglePanel: () => setState(() => _showPanel = !_showPanel),
                ),
                if (_cameraMode && tracking.phase != TrackingPhase.running)
                  _Banner('Camera: ${tracking.phase.name}${tracking.errorCode == null ? '' : ' (${tracking.errorCode})'}'),
                if (_showPanel) _InfoPanel(state: state, trackingStatus: _cameraMode ? tracking.frame?.status.name : null),
                const Spacer(),
                _Controls(state: state, controller: controller, cameraMode: _cameraMode),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        padding: const EdgeInsets.all(6),
        color: Colors.red.withValues(alpha: 0.6),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11)),
      );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.cameraMode,
    required this.canSwitch,
    required this.onClose,
    required this.onCameraMode,
    required this.onSwitchCamera,
    required this.onTogglePanel,
  });

  final bool cameraMode;
  final bool canSwitch;
  final VoidCallback onClose;
  final ValueChanged<bool> onCameraMode;
  final VoidCallback onSwitchCamera;
  final VoidCallback onTogglePanel;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            IconButton(key: const Key('ar-close'), onPressed: onClose, icon: const Icon(Icons.close, color: Colors.white)),
            const Expanded(child: Center(child: Text('3D RENDERER (DEV)', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)))),
            IconButton(onPressed: onTogglePanel, icon: const Icon(Icons.info_outline, color: Colors.white)),
            IconButton(
              key: const Key('ar-camera-toggle'),
              tooltip: cameraMode ? 'Neutral background' : 'Live camera',
              onPressed: () => onCameraMode(!cameraMode),
              icon: Icon(cameraMode ? Icons.videocam : Icons.videocam_off_outlined, color: Colors.white),
            ),
            if (canSwitch) IconButton(key: const Key('ar-switch'), onPressed: onSwitchCamera, icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white)),
          ],
        ),
      );
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.state, required this.trackingStatus});

  final ArRendererState state;
  final String? trackingStatus;

  @override
  Widget build(BuildContext context) {
    String f1(double v) => v.toStringAsFixed(1);
    final s = state.stats;
    final load = state.loaded;
    final r = state.report;
    final ready = state.ready;
    final lines = <String>[
      'renderer: ${state.phase.name}${ready == null ? '' : '  ${ready.backend} / ${ready.featureLevel}  ${ready.width}x${ready.height}'}',
      'draw ${f1(s.fps)} fps   cpu ${f1(s.avgFrameMs)} ms (max ${f1(s.maxFrameMs)})   frames ${s.totalFrames}   native heap ${f1(s.nativeHeapMb)} MB',
      if (state.selected != null) 'model: ${state.selected!.name}${state.loading ? '  loading...' : ''}',
      if (load != null) 'load ${f1(load.loadMs)} ms (read ${f1(load.readMs)}, parse ${f1(load.parseMs)})  entities ${load.entities}  renderables ${load.renderables}',
      if (r != null) 'glb ${(r.totalBytes / 1048576).toStringAsFixed(2)} MB  ${r.meshes.length} meshes  ${r.vertexCount} verts  ${r.triangleCount} tris',
      if (r != null) 'materials ${r.materials.map((m) => '${m.alphaMode}${m.doubleSided ? '+2sided' : ''}').join(', ')}',
      if (r != null)
        'textures ${r.images.map((i) => i.width == null ? '?' : '${i.width}x${i.height}').join(', ')}  (~${(r.textureBytesRgba / 1048576).toStringAsFixed(1)} MB RGBA)',
      if (r != null && r.size != null) 'size ${r.size!.map((v) => (v * 100).toStringAsFixed(1)).join(' x ')} cm',
      if (trackingStatus != null) 'tracking: $trackingStatus   pose inputs sent ${state.poseInputsSent}',
      if (state.loadErrorCode != null) 'LOAD ERROR: ${state.loadErrorCode}',
      for (final e in state.errors.reversed.take(3)) 'error: $e',
    ];
    return Container(
      key: const Key('ar-panel'),
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final l in lines) Text(l, style: TextStyle(color: l.startsWith('LOAD ERROR') || l.startsWith('error') ? Colors.redAccent : Colors.white, fontSize: 10.5, fontFamily: 'monospace'))],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.state, required this.controller, required this.cameraMode});

  final ArRendererState state;
  final ArRendererController controller;
  final bool cameraMode;

  @override
  Widget build(BuildContext context) {
    final a = state.adjust;
    final head = state.followHeadPose;
    void set(ModelAdjust v) => controller.updateAdjust(v);
    Widget slider(String name, double value, double min, double max, ValueChanged<double> onChanged) => Row(
          children: [
            SizedBox(width: 42, child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 11))),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(trackHeight: 2, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7)),
                child: Slider(key: Key('ar-slider-$name'), value: value.clamp(min, max).toDouble(), min: min, max: max, onChanged: onChanged),
              ),
            ),
            SizedBox(width: 48, child: Text(value.toStringAsFixed(2), style: const TextStyle(color: Colors.white70, fontSize: 10))),
          ],
        );
    return Container(
      color: Colors.black.withValues(alpha: 0.6),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 34,
            // Ten chips: a plain scroll view builds them all (a lazy list would hide the later ones from tests and screen readers).
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final m in ArModelCatalog.all)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: Key('ar-model-${m.id}'),
                        label: Text(m.name, style: const TextStyle(fontSize: 11)),
                        selected: state.selected == m,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => controller.selectModel(m),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 6,
            children: [
              FilterChip(key: const Key('ar-visible'), label: const Text('visible', style: TextStyle(fontSize: 11)), selected: state.modelVisible, visualDensity: VisualDensity.compact, onSelected: controller.setVisible),
              FilterChip(key: const Key('ar-recenter'), label: const Text('pivot at centre', style: TextStyle(fontSize: 11)), selected: state.recenter, visualDensity: VisualDensity.compact, onSelected: controller.setRecenter),
              if (cameraMode)
                FilterChip(key: const Key('ar-follow-pose'), label: const Text('follow head pose (raw, unaligned)', style: TextStyle(fontSize: 11)), selected: head, visualDensity: VisualDensity.compact, onSelected: controller.setFollowHeadPose),
              ActionChip(key: const Key('ar-reset'), label: const Text('reset', style: TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact, onPressed: controller.resetAdjust),
            ],
          ),
          slider('x', a.x, -0.3, 0.3, (v) => set(a.copyWith(x: v))),
          slider('y', a.y, -0.3, 0.3, (v) => set(a.copyWith(y: v))),
          slider('z', a.z, head ? -0.2 : -1.5, head ? 0.2 : -0.2, (v) => set(a.copyWith(z: v))),
          slider('yaw', a.yaw, -180, 180, (v) => set(a.copyWith(yaw: v))),
          slider('pitch', a.pitch, -90, 90, (v) => set(a.copyWith(pitch: v))),
          slider('roll', a.roll, -180, 180, (v) => set(a.copyWith(roll: v))),
          slider('scale', a.scale, 0.2, 3, (v) => set(a.copyWith(scale: v))),
        ],
      ),
    );
  }
}
