import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/photo_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../ads/application/ad_controller.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../../filters/domain/explore_filter.dart';
import '../application/camera_controller.dart';
import '../application/camera_state.dart';
import '../ar/face_debug_painter.dart';
import '../domain/camera_models.dart';
import '../domain/face_models.dart';
import '../../custom_ar/face_tracking/face_tracking_debug_flag.dart';
import '../../custom_ar/prototype/presentation/custom_ar_debug_overlay.dart';
import '../../custom_ar/look/presentation/complete_look_sheet.dart';
import '../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../custom_ar/prototype/domain/custom_ar_catalog.dart';
import '../../custom_ar/prototype/domain/look_rules.dart';
import 'camera_status_views.dart';
import '../../filters/presentation/filter_browser.dart';

/// Full-screen camera: live preview, camera switch, flash, capture, filter
/// activation and clear permission / error states. Locked to portrait.
class CameraScreen extends ConsumerStatefulWidget {
  const CameraScreen({this.tryOn, super.key});

  /// Set when the camera was opened from Explore's "Try On": the filter to start with.
  final TryOnRequest? tryOn;

  @override
  ConsumerState<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends ConsumerState<CameraScreen> with WidgetsBindingObserver {
  bool _filtersOpen = false;
  bool _flash = false; // white shutter flash
  StreamSubscription<LookConflict>? _conflicts;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    // Start after the first frame so provider state changes don't happen mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = ref.read(cameraControllerProvider.notifier);
      // Complete Look: say so when a choice changed another one (a beard that has its own moustache and a moustache never share the face).
      _conflicts = controller.customEngine.conflicts.listen(_onLookConflict);
      controller.startWith(widget.tryOn);
    });
  }

  void _onLookConflict(LookConflict c) {
    if (!mounted) return;
    final l10n = context.l10n;
    AppMessages.info(
      context,
      switch (c.kind) {
        LookConflictKind.moustacheReplacedByBeard => l10n.lookMoustacheReplaced(c.beardName, c.moustacheName ?? ''),
        LookConflictKind.beardAlreadyHasMoustache => l10n.lookBeardHasMoustache(c.beardName, c.moustacheName ?? ''),
      },
    );
  }

  Future<void> _openLook() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        // The camera stays visible above the sheet, so the look can be judged on the live face.
        barrierColor: Colors.transparent,
        builder: (_) => const _CameraLookSheet(),
      );

  @override
  void dispose() {
    unawaited(_conflicts?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []); // restore app default
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = ref.read(cameraControllerProvider.notifier);
    switch (state) {
      case AppLifecycleState.resumed:
        controller.onForeground();
      // `inactive` also fires for the system permission dialog and overlays, so
      // it must not release the camera; only a real background transition does.
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        controller.onBackground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _capture() async {
    HapticFeedback.mediumImpact();
    final outcome = await ref.read(cameraControllerProvider.notifier).capture();
    if (!mounted || outcome == null) return;
    if (outcome.isSaved) {
      // Brief white flash as shutter feedback, then confirmation.
      setState(() => _flash = true);
      Future<void>.delayed(const Duration(milliseconds: 140), () {
        if (mounted) setState(() => _flash = false);
      });
      AppMessages.success(context, context.l10n.cameraSaved);
      ref.read(adControllerProvider.notifier).recordPhotoSaved();
    } else {
      _showFailure(outcome);
    }
  }

  void _showFailure(CaptureOutcome outcome) {
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: scheme.errorContainer,
          content: Text(captureFailureText(context.l10n, outcome),
              style: TextStyle(color: scheme.onErrorContainer)),
          action: outcome.needsSettings
              ? SnackBarAction(
                  label: context.l10n.homeSettings,
                  textColor: scheme.onErrorContainer,
                  onPressed: () => AppSettings.openAppSettings(),
                )
              : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cameraControllerProvider);
    final controller = ref.read(cameraControllerProvider.notifier);

    // Surface transient failures (flash, capture, filter) as messages.
    ref.listen<CameraNotice?>(cameraControllerProvider.select((s) => s.isReady ? s.notice : null),
        (_, notice) {
      if (notice != null) {
        AppMessages.error(context, cameraNoticeText(context.l10n, notice));
        controller.clearMessage();
      }
    });

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _body(state, controller),
          if (_flash) const IgnorePointer(child: ColoredBox(color: Colors.white)),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(child: _TopBar(state: state)),
          ),
          if (state.isReady)
            Positioned(
              right: AppSpacing.sm,
              top: 0,
              child: SafeArea(child: Padding(padding: const EdgeInsets.only(top: 64), child: _SideToolbar(state: state))),
            ),
          if (state.isReady)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Complete Look: only the 3D camera can combine a hairstyle, a beard and a moustache.
                    if (state.backend == CameraBackend.custom3d)
                      _LookButton(active: state.customActiveIds.isNotEmpty, onPressed: _openLook),
                    if (_filtersOpen) const FilterBrowser(),
                    _BottomBar(
                      state: state,
                      onCapture: _capture,
                      filtersOpen: _filtersOpen,
                      onToggleFilters: () => setState(() => _filtersOpen = !_filtersOpen),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(CameraState state, CameraScreenController controller) {
    switch (state.phase) {
      case CameraPhase.initializing:
      case CameraPhase.paused:
        return const Center(child: CircularProgressIndicator(color: Colors.white));
      case CameraPhase.permissionDenied:
        return CameraPermissionView(
          restricted: false,
          onAllow: controller.initialize,
        );
      case CameraPhase.permissionRestricted:
        return CameraPermissionView(
          restricted: true,
          onAllow: controller.initialize,
        );
      case CameraPhase.noCamera:
        return CameraErrorView(onRetry: controller.initialize, noCamera: true);
      case CameraPhase.error:
        return CameraErrorView(onRetry: controller.initialize);
      case CameraPhase.ready:
        return _Preview(state: state);
    }
  }
}

class _Preview extends ConsumerWidget {
  const _Preview({required this.state});

  final CameraState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The pair in use: the Camera Kit one, or the Flutter camera plugin + 2D overlay (also the fallback).
    final controller = ref.read(cameraControllerProvider.notifier);
    final camera = controller.activeCamera;
    final engine = controller.activeEngine;
    // Cover-fit the preview: scale until it fills the screen, cropping overflow. Camera Kit renders
    // full-bleed itself, so its native view is shown as is.
    final aspect = state.previewAspectRatio;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (controller.previewFillsViewport)
          camera.buildPreview()
        else
          ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(width: aspect * 1000, height: 1000, child: camera.buildPreview()),
            ),
          ),
        // AR engine output (filters) sits directly over the preview.
        engine.buildOverlay(context),
        // Development only: the custom 3D engine's landmarks, boxes and numbers (the button is hidden in production).
        if (state.debugOverlay && state.backend == CameraBackend.custom3d)
          CustomArDebugOverlay(camera: controller.customCamera, engine: controller.customEngine),
        if (state.debugOverlay && state.faceFrame.faces.isNotEmpty)
          IgnorePointer(
            child: CustomPaint(painter: FaceDebugPainter(state.faceFrame), size: Size.infinite),
          ),
        if (state.switching)
          const ColoredBox(
            color: Colors.black54,
            child: Center(child: CircularProgressIndicator(color: Colors.white)),
          ),
      ],
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.state});

  final CameraState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      child: Row(
        children: [
          _RoundButton(
            icon: Icons.close,
            tooltip: l10n.cameraClose,
            onPressed: () => context.pop(),
          ),
          // Flexible so the status chip shrinks instead of overflowing on narrow screens.
          Expanded(
            child: Center(
              child: state.isReady && state.trackingActive
                  ? FittedBox(fit: BoxFit.scaleDown, child: _TrackingChip(status: state.trackingStatus))
                  : const SizedBox.shrink(),
            ),
          ),
          const SizedBox(width: 48), // keeps the status chip centred
        ],
      ),
    );
  }
}

/// The vertical tool column on the right edge (Snapchat style): flip camera, flash and the development face-tracking switch.
class _SideToolbar extends ConsumerWidget {
  const _SideToolbar({required this.state});

  final CameraState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(cameraControllerProvider.notifier);
    final l10n = context.l10n;
    final gap = const SizedBox(height: AppSpacing.sm);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (state.canSwitch) ...[
          _RoundButton(
            icon: Icons.cameraswitch_outlined,
            tooltip: l10n.cameraSwitch,
            onPressed: state.switching ? null : controller.switchCamera,
          ),
          gap,
        ],
        if (state.supportsFlash) ...[
          _RoundButton(
            icon: switch (state.flash) {
              CameraFlash.off => Icons.flash_off,
              CameraFlash.auto => Icons.flash_auto,
              CameraFlash.on => Icons.flash_on,
            },
            tooltip: l10n.cameraFlashLabel(switch (state.flash) {
              CameraFlash.off => l10n.cameraFlashOff,
              CameraFlash.auto => l10n.cameraFlashAuto,
              CameraFlash.on => l10n.cameraFlashOn,
            }),
            onPressed: controller.cycleFlash,
          ),
          gap,
        ],
        // The face-tracking diagnostic (the face-sparkle button the client knew as "Face+") is a developer tool: it exists only in
        // builds made with --dart-define=FACE_TRACKING_DEBUG=true, never in a customer build, staging or production.
        if (faceTrackingDebugEnabled && state.backend != CameraBackend.cameraKit)
          _RoundButton(
            icon: Icons.face_retouching_natural,
            tooltip: state.debugOverlay ? l10n.cameraTrackingHide : l10n.cameraTrackingShow,
            selected: state.debugOverlay,
            onPressed: () => controller.setDebugOverlay(!state.debugOverlay),
          ),
      ],
    );
  }
}

class _BottomBar extends ConsumerWidget {
  const _BottomBar({
    required this.state,
    required this.onCapture,
    required this.filtersOpen,
    required this.onToggleFilters,
  });

  final CameraState state;
  final VoidCallback onCapture;
  final bool filtersOpen;
  final VoidCallback onToggleFilters;

  /// Opens the gallery. The 3D renderer has ONE surface: the gallery's photo try-on needs it, so the live 3D camera lets go of the
  /// camera and the surface first and comes back when the gallery is closed (never two camera sessions, never two 3D surfaces).
  Future<void> _openGallery(BuildContext context, WidgetRef ref) async {
    if (state.backend != CameraBackend.custom3d) {
      await context.push(AppRoutes.gallery);
      return;
    }
    final controller = ref.read(cameraControllerProvider.notifier);
    await controller.onBackground();
    if (!context.mounted) return;
    await context.push(AppRoutes.gallery);
    if (context.mounted) unawaited(controller.onForeground());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.lg),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          SizedBox(
            width: 64,
            child: _RoundButton(
              icon: Icons.photo_library_outlined,
              tooltip: l10n.cameraGallery,
              onPressed: () => _openGallery(context, ref),
            ),
          ),
          _Shutter(capturing: state.capturing, onCapture: onCapture, label: l10n.cameraTakePhoto),
          SizedBox(
            width: 64,
            child: _RoundButton(
              icon: Icons.auto_awesome,
              tooltip: l10n.cameraFilters,
              selected: filtersOpen || state.activeFilter != null,
              onPressed: onToggleFilters,
            ),
          ),
        ],
      ),
    );
  }
}

/// The "Preview Complete Look" pill above the bottom bar: one labelled button, no extra toolbar icons on the camera.
class _LookButton extends StatelessWidget {
  const _LookButton({required this.active, required this.onPressed});

  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: Material(
          color: active ? Colors.white : const Color(0x8C000000),
          shape: const StadiumBorder(),
          child: InkWell(
            key: const Key('look-button'),
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.layers_outlined, size: 18, color: active ? Colors.black : Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    context.l10n.lookPreviewButton,
                    style: TextStyle(color: active ? Colors.black : Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// The sheet's camera wiring: the engine's layers in, the controller's calls out.
class _CameraLookSheet extends ConsumerWidget {
  const _CameraLookSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(cameraControllerProvider.notifier);
    // Rebuild whenever a layer changes or a model is loading.
    ref.watch(cameraControllerProvider.select((s) => s.customActiveIds));
    final loading = ref.watch(cameraControllerProvider.select((s) => s.loadingFilterId));
    final library = ref.watch(customArLibraryProvider).value ?? CustomArLibrary.prototype;
    return CompleteLookSheet(
      library: library,
      look: controller.customEngine.look,
      loadingId: loading,
      onChoose: (spec) => controller.selectFilter(spec.toArFilter()),
      onRemove: controller.removeLookSlot,
      onReset: controller.resetLook,
    );
  }
}

/// The shutter: a white ring with a solid centre that shrinks a little under the finger (instant tactile feedback).
class _Shutter extends StatefulWidget {
  const _Shutter({required this.capturing, required this.onCapture, required this.label});

  final bool capturing;
  final VoidCallback onCapture;
  final String label;

  @override
  State<_Shutter> createState() => _ShutterState();
}

class _ShutterState extends State<_Shutter> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        child: GestureDetector(
          onTapDown: widget.capturing ? null : (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.capturing ? null : widget.onCapture,
          child: AnimatedScale(
            scale: _down ? 0.9 : 1.0,
            duration: const Duration(milliseconds: 90),
            child: Container(
              width: 82,
              height: 82,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4.5),
                boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 12)],
              ),
              child: widget.capturing
                  ? const Padding(
                      padding: EdgeInsets.all(18),
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
                    )
                  : const DecoratedBox(decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
            ),
          ),
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
        tooltip: tooltip,
        onPressed: onPressed,
        isSelected: selected,
        style: IconButton.styleFrom(
          backgroundColor: selected ? Colors.white : const Color(0x73000000),
          foregroundColor: selected ? Colors.black : Colors.white,
          minimumSize: const Size(48, 48),
        ),
        icon: Icon(icon),
      );
}

class _TrackingChip extends StatelessWidget {
  const _TrackingChip({required this.status});

  final FaceTrackingStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (label, color) = switch (status) {
      FaceTrackingStatus.tracking => (l10n.cameraFaceTracked, Colors.greenAccent),
      FaceTrackingStatus.lost => (l10n.cameraFaceLost, Colors.orangeAccent),
      FaceTrackingStatus.searching => (l10n.cameraFaceSearching, Colors.white70),
      FaceTrackingStatus.idle => ('', Colors.transparent),
    };
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 10, color: color),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
        ],
      ),
    );
  }
}
