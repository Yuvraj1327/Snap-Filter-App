import 'dart:async';

import 'package:flutter/material.dart';

import '../../face_tracking/domain/face_tracking_models.dart';
import '../../face_tracking/presentation/face_tracking_painter.dart';
import '../../renderer/domain/renderer_models.dart';
import '../data/custom_ar_camera_service.dart';
import '../data/custom_ar_engine.dart';

/// Development-only view of the custom 3D engine: MediaPipe landmarks and head axes, the models' projected bounding boxes, and
/// the numbers that matter (yaw / pitch / roll, model position, tracker and render FPS, tracking latency).
///
/// It is shown only when the camera screen's developer button is on (the button itself is hidden in production builds) and
/// it never takes touches. There are no alignment controls anywhere: the fit is automatic.
class CustomArDebugOverlay extends StatefulWidget {
  const CustomArDebugOverlay({super.key, required this.camera, required this.engine});

  final CustomArCameraService camera;
  final CustomArEngine engine;

  @override
  State<CustomArDebugOverlay> createState() => _CustomArDebugOverlayState();
}

class _CustomArDebugOverlayState extends State<CustomArDebugOverlay> {
  final _frame = ValueNotifier<FaceTrackingFrame?>(null);
  final _debug = ValueNotifier<RendererDebug?>(null);
  final _stats = ValueNotifier<RendererStats>(RendererStats.zero);
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _subs
      ..add(widget.camera.tracking.frames.listen((f) => _frame.value = f))
      ..add(widget.engine.debug.listen((d) => _debug.value = d))
      ..add(widget.engine.stats.listen((s) => _stats.value = s));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _frame.dispose();
    _debug.dispose();
    _stats.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        key: const Key('custom-ar-debug'),
        children: [
          ValueListenableBuilder<FaceTrackingFrame?>(
            valueListenable: _frame,
            builder: (_, frame, _) {
              final channel = frame == null ? null : (frame.smoothed ?? frame.raw);
              if (frame == null || channel == null || !frame.faceFound) return const SizedBox.shrink();
              return CustomPaint(
                size: Size.infinite,
                painter: FaceTrackingPainter(
                  frame: frame,
                  channel: channel,
                  options: const FaceOverlayOptions(points: true, outline: true, features: false, jawAndCheeks: false, axes: true),
                ),
              );
            },
          ),
          ValueListenableBuilder<RendererDebug?>(
            valueListenable: _debug,
            builder: (_, debug, _) => ValueListenableBuilder<FaceTrackingFrame?>(
              valueListenable: _frame,
              builder: (_, frame, _) => CustomPaint(
                size: Size.infinite,
                painter: _BoxPainter(debug, mirrored: frame?.mirrored ?? true),
              ),
            ),
          ),
          Align(
            alignment: Alignment.topLeft,
            child: Padding(
              // Below the top bar.
              padding: const EdgeInsets.only(left: 8, top: 72),
              child: ListenableBuilder(
                listenable: Listenable.merge([_frame, _debug, _stats]),
                builder: (_, _) => _Hud(frame: _frame.value, debug: _debug.value, stats: _stats.value),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoxPainter extends CustomPainter {
  _BoxPainter(this.debug, {required this.mirrored});

  final RendererDebug? debug;
  final bool mirrored;

  static const _colors = {'hair': Colors.amberAccent, 'beard': Colors.lightGreenAccent};

  @override
  void paint(Canvas canvas, Size size) {
    final d = debug;
    if (d == null) return;
    for (final slot in d.slots) {
      final b = slot.bbox;
      if (!slot.shown || b == null || b.length != 4) continue;
      // The renderer's box is in the overlay's own (un-flipped) coordinates; the overlay is mirrored for the front camera.
      final left = mirrored ? 1 - b[2] : b[0];
      final right = mirrored ? 1 - b[0] : b[2];
      final rect = Rect.fromLTRB(left * size.width, b[1] * size.height, right * size.width, b[3] * size.height);
      canvas.drawRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _colors[slot.slot] ?? Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(_BoxPainter old) => !identical(old.debug, debug) || old.mirrored != mirrored;
}

class _Hud extends StatelessWidget {
  const _Hud({required this.frame, required this.debug, required this.stats});

  final FaceTrackingFrame? frame;
  final RendererDebug? debug;
  final RendererStats stats;

  @override
  Widget build(BuildContext context) {
    String f(double v, [int d = 1]) => v.toStringAsFixed(d);
    final lines = <String>[];
    final fr = frame;
    if (fr == null) {
      lines.add('tracking: waiting for frames');
    } else {
      lines.add('tracking ${fr.status.name}  face ${fr.faceFound ? 'yes' : 'no'}  confidence n/a (MediaPipe gives none)');
      lines.add('camera ${f(fr.stats.cameraFps)} fps  tracker ${f(fr.stats.trackerFps)} fps  inference ${f(fr.stats.inferenceMs)} ms  ${fr.delegate}');
      lines.add('dropped ${fr.stats.droppedFrames}  invalid ${fr.stats.invalidFrames}  frame ${fr.width}x${fr.height}');
      final pose = (fr.smoothed ?? fr.raw)?.pose;
      if (pose != null) lines.add('head yaw ${f(pose.yaw, 0)}  pitch ${f(pose.pitch, 0)}  roll ${f(pose.roll, 0)}  dist ${f(pose.tz.abs(), 0)} cm');
    }
    lines.add('render ${f(stats.fps)} fps  cpu ${f(stats.avgFrameMs)} ms  tracking→render ${f(debug?.trackingToRenderMs ?? stats.trackingToRenderMs)} ms');
    lines.add('native heap ${f(stats.nativeHeapMb, 0)} MB  skipped ${stats.skipped}');
    final d = debug;
    if (d != null) {
      lines.add('sample age ${f(d.sampleAgeMs, 0)} ms  fov ${f(d.visibleVfov)}°  ${d.status}');
      for (final s in d.slots) {
        final p = s.position;
        lines.add('${s.slot}: ${s.shown ? 'shown' : 'hidden'}  yaw ${f(s.yaw, 0)} pitch ${f(s.pitch, 0)} roll ${f(s.roll, 0)}');
        if (p != null) lines.add('  pos ${f(p[0] * 100)}, ${f(p[1] * 100)}, ${f(p[2] * 100)} cm  fit ${f(s.sx, 2)}/${f(s.sy, 2)}/${f(s.sz, 2)} n=${s.shapeSamples}');
        if (s.slot == 'beard') lines.add('  jaw ${f(s.jawWeight, 2)}');
      }
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Text(
          lines.join('\n'),
          key: const Key('custom-ar-debug-hud'),
          style: const TextStyle(color: Colors.white, fontSize: 9.5, fontFamily: 'monospace', height: 1.25),
        ),
      ),
    );
  }
}
