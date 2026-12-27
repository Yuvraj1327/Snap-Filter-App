import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/photo_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/wave_page.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/app_logger.dart';
import '../../custom_ar/look/presentation/complete_look_sheet.dart';
import '../../custom_ar/prototype/application/custom_ar_providers.dart';
import '../../custom_ar/prototype/data/custom_ar_engine.dart';
import '../../custom_ar/prototype/domain/custom_ar_catalog.dart';
import '../../custom_ar/prototype/domain/look_rules.dart';
import '../../custom_ar/renderer/application/ar_renderer_controller.dart' show arRendererRepositoryProvider;
import '../../custom_ar/renderer/data/ar_renderer_repository.dart';
import '../../custom_ar/renderer/domain/renderer_models.dart';
import '../application/gallery_providers.dart';
import '../application/photo_try_on_providers.dart';
import '../domain/photo_models.dart';

enum _Phase { checking, ready, unavailable, noFace, failed }

/// Try hairstyles, beards and moustaches on a photo chosen from the gallery.
///
/// This is a STILL-PHOTO preview, not live AR: the face is found once in the photo (same MediaPipe model as the camera, on the
/// device) and the same 3D renderer fits the styles to it. The photo does not move, so nothing is tracked and nothing follows a
/// head turn; the screen says so. The user's original photo is never modified: the preview is saved as a new picture, on request.
///
/// The photo is shown in a box with the photo's own aspect ratio and the transparent 3D surface fills exactly that box, so the
/// overlay and the picture share one coordinate system (no cover-fit crop to get wrong). Where the 3D renderer is not available
/// (iOS has none yet, or an old Android) the photo is still shown, with a plain explanation.
class PhotoTryOnScreen extends ConsumerStatefulWidget {
  const PhotoTryOnScreen({required this.photo, super.key});

  final PickedPhoto photo;

  @override
  ConsumerState<PhotoTryOnScreen> createState() => _PhotoTryOnScreenState();
}

class _PhotoTryOnScreenState extends ConsumerState<PhotoTryOnScreen> {
  _Phase _phase = _Phase.checking;
  // The engine provider is autoDispose and the screen only reads it: without a listener every read could build a NEW engine and
  // throw the previous one (and the chosen look) away. This subscription keeps one engine for the whole life of the screen.
  late final ProviderSubscription<CustomArEngine> _engineKeepAlive;
  late final CustomArEngine _engine;
  StillPhotoResult? _still;
  StreamSubscription<void>? _ready;
  StreamSubscription<void>? _changes;
  StreamSubscription<LookConflict>? _conflicts;
  StreamSubscription<CustomArFailure>? _failures;
  final _sheetTick = ValueNotifier<int>(0);
  String? _loadingId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _engineKeepAlive = ref.listenManual(photoTryOnEngineProvider, (_, _) {});
    _engine = _engineKeepAlive.read();
    unawaited(_prepare());
  }

  @override
  void dispose() {
    unawaited(_ready?.cancel());
    unawaited(_changes?.cancel());
    unawaited(_conflicts?.cancel());
    unawaited(_failures?.cancel());
    _sheetTick.dispose();
    _engineKeepAlive.close();
    super.dispose();
  }

  Future<void> _prepare() async {
    final renderer = ref.read(arRendererRepositoryProvider);
    final engine = _engine;
    try {
      final availability = await renderer.availability();
      if (!mounted) return;
      if (!availability.available) {
        setState(() => _phase = _Phase.unavailable);
        return;
      }
      final still = await renderer.trackStill(widget.photo.path);
      if (!mounted) return;
      if (!still.found) {
        setState(() {
          _still = still;
          _phase = _Phase.noFace;
        });
        return;
      }
      // Listen before the surface exists: the face can only be handed to the renderer after it announces `ready` (and again after
      // the surface is recreated), and the engine loads the chosen models on the same event.
      _ready = renderer.ready.listen((_) => unawaited(_publish(renderer)));
      _changes = engine.changes.listen((_) => _bump());
      _conflicts = engine.conflicts.listen(_onConflict);
      _failures = engine.failures.listen(_onFailure);
      await engine.initialize();
      if (!mounted) return;
      setState(() {
        _still = still;
        _phase = _Phase.ready;
      });
    } on RendererFailure catch (e) {
      AppLogger.error('Photo try-on could not start: ${e.code}');
      if (!mounted) return;
      final unsupported = e.code == 'unsupported_platform' || e.code == 'unsupported_sdk' || e.code == 'renderer_not_ready';
      setState(() => _phase = unsupported ? _Phase.unavailable : _Phase.failed);
    } on Object catch (e) {
      AppLogger.error('Photo try-on could not start', e);
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  Future<void> _publish(ArRendererRepository renderer) async {
    try {
      await renderer.publishStill();
    } on Object catch (e) {
      AppLogger.error('The photo face could not be handed to the renderer', e);
    }
  }

  void _bump() {
    _sheetTick.value++;
    if (mounted) setState(() {});
  }

  void _onConflict(LookConflict c) {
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

  void _onFailure(CustomArFailure f) {
    if (!mounted) return;
    final l10n = context.l10n;
    final name = f.filter.name;
    AppMessages.error(
      context,
      switch (f.code) {
        'offline' => l10n.cameraNoticeFilterOffline(name),
        'download_failed' || 'corrupt' => l10n.cameraNoticeFilterLoad(name),
        _ => l10n.cameraNoticeFilterApply(name),
      },
    );
  }

  Future<void> _choose(CustomArFilterSpec spec) async {
    final engine = _engine;
    _loadingId = spec.filterId;
    _bump();
    try {
      await engine.applyFilter(spec.toArFilter());
    } on Object catch (e) {
      AppLogger.error('Photo try-on filter failed', e);
    } finally {
      _loadingId = null;
      _bump();
    }
  }

  Future<void> _save() async {
    final still = _still;
    if (_saving || still == null) return;
    setState(() => _saving = true);
    final l10n = context.l10n;
    String? composed;
    try {
      final composite = await ref.read(arRendererRepositoryProvider).captureComposite(background: still.path);
      composed = composite.path;
      await ref.read(gallerySaverProvider).save(composite.path);
      if (mounted) AppMessages.success(context, l10n.galleryTrySaved);
    } on PhotoFailure catch (e) {
      if (mounted) AppMessages.error(context, photoFailureText(l10n, e, PhotoOperation.save));
    } on Object catch (e) {
      AppLogger.error('Photo try-on preview could not be saved', e);
      if (mounted) AppMessages.error(context, l10n.galleryTrySaveFailed);
    } finally {
      if (composed != null) unawaited(File(composed).delete().then<void>((_) {}, onError: (Object _) {}));
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openLook() {
    final engine = _engine;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.transparent, // the photo stays visible above the sheet
      builder: (_) => ListenableBuilder(
        listenable: _sheetTick,
        builder: (context, _) => Consumer(
          builder: (context, ref, _) {
            final library = ref.watch(customArLibraryProvider).value ?? CustomArLibrary.prototype;
            return CompleteLookSheet(
              library: library,
              look: engine.look,
              loadingId: _loadingId,
              photo: true,
              dark: false,
              onChoose: (spec) => unawaited(_choose(spec)),
              onRemove: (slot) => unawaited(engine.removeSlot(slot)),
              onReset: () => unawaited(engine.applyFilter(null)),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return WavePage(
      title: l10n.galleryTryTitle,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _stage(context)),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: _controls(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stage(BuildContext context) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final still = _still;
    switch (_phase) {
      case _Phase.checking:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(key: Key('photo-try-checking')),
              const SizedBox(height: AppSpacing.md),
              Text(l10n.galleryTryFinding, style: TextStyle(color: style.body)),
            ],
          ),
        );
      case _Phase.unavailable:
        return _Message(
          key: const Key('photo-try-unavailable'),
          icon: Icons.view_in_ar_outlined,
          text: l10n.galleryTryUnavailable,
          photoPath: widget.photo.path,
        );
      case _Phase.failed:
        return _Message(key: const Key('photo-try-failed'), icon: Icons.error_outline, text: l10n.galleryTryFailed);
      case _Phase.noFace:
        return _Message(
          key: const Key('photo-try-no-face'),
          icon: Icons.face_retouching_off,
          text: l10n.galleryTryNoFace,
          photoPath: still?.path ?? widget.photo.path,
        );
      case _Phase.ready:
        final engine = _engine;
        return Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: still!.aspect,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(File(still.path), key: const Key('photo-try-image'), fit: BoxFit.fill),
                          // The 3D surface has the photo's own aspect: no crop, so it lines up with the face found in the photo.
                          engine.buildOverlay(context),
                          Positioned(
                            top: 10,
                            left: 10,
                            child: _Badge(key: const Key('photo-try-badge'), label: l10n.galleryTryStillBadge),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                l10n.galleryTryNote,
                key: const Key('photo-try-note'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: style.body),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );
    }
  }

  Widget _controls(BuildContext context) {
    final l10n = context.l10n;
    final ready = _phase == _Phase.ready;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ready) ...[
          GradientButton(
            key: const Key('photo-try-look'),
            label: l10n.lookPreviewButton,
            icon: Icons.layers_outlined,
            onPressed: () => unawaited(_openLook()),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _SecondaryButton(
                  key: const Key('photo-try-save'),
                  label: l10n.galleryTrySave,
                  icon: Icons.download_rounded,
                  busy: _saving,
                  onPressed: _save,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _SecondaryButton(
                  key: const Key('photo-try-change'),
                  label: l10n.galleryTryChange,
                  icon: Icons.photo_library_outlined,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ] else if (_phase != _Phase.checking)
          _SecondaryButton(
            key: const Key('photo-try-change'),
            label: l10n.galleryTryChange,
            icon: Icons.photo_library_outlined,
            onPressed: () => Navigator.of(context).pop(),
          ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.photoPath, super.key});

  final IconData icon;
  final String text;
  final String? photoPath;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (photoPath != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: Image.file(File(photoPath!), fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(color: style.tint, shape: BoxShape.circle),
                child: Icon(icon, size: 36, color: style.accent),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: style.body)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({required this.label, required this.icon, required this.onPressed, this.busy = false, super.key});

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return OutlinedButton.icon(
      onPressed: busy ? null : onPressed,
      icon: busy
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon, size: 20),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: const StadiumBorder(),
        foregroundColor: style.accent,
        backgroundColor: style.light ? Colors.white : null,
        side: BorderSide(color: style.accent.withValues(alpha: 0.5), width: 1.4),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
  }
}
