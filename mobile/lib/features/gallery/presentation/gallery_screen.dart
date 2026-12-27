import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/photo_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/wave_page.dart';
import '../../../theme/app_spacing.dart';
import '../application/gallery_providers.dart';
import '../domain/photo_models.dart';
import 'photo_try_on_screen.dart';

/// Pick a photo from the device gallery (system picker; no broad storage
/// permission) or jump to the photo app to see photos saved by this app.
/// The chosen photo stays on the device: nothing is uploaded.
class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key});

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  PickedPhoto? _photo;
  bool _busy = false;
  PhotoFailure? _failure;

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final picked = await ref.read(galleryPickerProvider).pick();
      if (!mounted) return;
      // Cancelling keeps whatever was shown before.
      setState(() => _photo = picked ?? _photo);
    } on PhotoFailure catch (e) {
      if (mounted) setState(() => _failure = e);
    } on Object {
      if (mounted) {
        setState(() => _failure =
            const PhotoFailure(PhotoFailureKind.failed, 'The gallery could not be opened.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens the still-photo try-on for the chosen photo (a full-screen page above the shell).
  Future<void> _tryOn() async {
    final photo = _photo;
    if (photo == null) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(builder: (_) => PhotoTryOnScreen(photo: photo)),
    );
  }

  Future<void> _openPhotos() async {
    try {
      await ref.read(gallerySaverProvider).openGallery();
    } on PhotoFailure catch (e) {
      if (mounted) {
        AppMessages.error(context, photoFailureText(context.l10n, e, PhotoOperation.openPhotosApp));
      }
    } on Object {
      if (mounted) AppMessages.error(context, context.l10n.galleryPhotosAppFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final failure = _failure;
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    return WavePage(
      title: l10n.galleryTitle,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: failure != null
                  ? _FailureView(failure: failure)
                  : _photo == null
                      ? _StateCard(
                          icon: Icons.photo_library_outlined,
                          title: l10n.galleryNoPhoto,
                          message: '${l10n.galleryTryIntro}\n\n${l10n.galleryNoPhotoBody(galleryAlbumLabel)}',
                        )
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: style.card,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: style.cardBorder),
                              boxShadow: const [
                                BoxShadow(color: Color(0x1F0A74E8), blurRadius: 24, offset: Offset(0, 8)),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: InteractiveViewer(
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.sm),
                                  child: Image.file(
                                    File(_photo!.path),
                                    key: const Key('picked-photo'),
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => _StateCard(
                                      icon: Icons.broken_image_outlined,
                                      title: l10n.galleryCannotShow,
                                      message: l10n.galleryTryDifferent,
                                      framed: false,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                children: [
                  if (_photo != null) ...[
                    GradientButton(
                      key: const Key('gallery-try-on'),
                      label: l10n.galleryTryButton,
                      icon: Icons.layers_outlined,
                      onPressed: _tryOn,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  _OutlinePillButton(
                    key: const Key('gallery-choose'),
                    label: l10n.galleryChoose,
                    icon: Icons.add_photo_alternate_outlined,
                    loading: _busy,
                    onPressed: _pick,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _OutlinePillButton(
                    label: l10n.galleryOpenPhotos,
                    icon: Icons.open_in_new_rounded,
                    onPressed: _openPhotos,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Album name shown to the user (matches what the saver creates).
const String galleryAlbumLabel = 'New Looks';

class _FailureView extends StatelessWidget {
  const _FailureView({required this.failure});

  final PhotoFailure failure;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _StateCard(
      icon: failure.needsSettings ? Icons.lock_outline : Icons.error_outline,
      title: switch (failure.kind) {
        PhotoFailureKind.permissionDenied => l10n.galleryAccessOff,
        PhotoFailureKind.unsupportedFormat => l10n.galleryUnsupported,
        _ => l10n.gallerySomethingWrong,
      },
      message: photoFailureText(l10n, failure, PhotoOperation.pick),
      actionLabel: failure.needsSettings ? l10n.commonOpenSettings : null,
      onAction: failure.needsSettings ? () => AppSettings.openAppSettings() : null,
    );
  }
}

/// The empty / error state: a soft card with a big tinted icon, a bold title and a short message.
class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.framed = true,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    final theme = Theme.of(context);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(color: style.tint, shape: BoxShape.circle),
          child: Icon(icon, size: 46, color: style.accent),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(color: style.navy, fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
        if (message != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            message!,
            style: theme.textTheme.bodyMedium?.copyWith(color: style.body),
            textAlign: TextAlign.center,
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: AppSpacing.lg),
          GradientButton(label: actionLabel!, onPressed: onAction!),
        ],
      ],
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
          child: framed
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: style.card,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: style.cardBorder),
                    boxShadow: const [
                      BoxShadow(color: Color(0x1A0A74E8), blurRadius: 24, offset: Offset(0, 8)),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 32),
                    child: content,
                  ),
                )
              : content,
        ),
      ),
    );
  }
}

/// The secondary action: a white pill with a blue outline.
class _OutlinePillButton extends StatelessWidget {
  const _OutlinePillButton({required this.label, required this.icon, required this.onPressed, this.loading = false, super.key});

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final style = WaveStyle.of(context);
    return OutlinedButton.icon(
      onPressed: loading ? null : onPressed,
      icon: loading
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon, size: 20),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        shape: const StadiumBorder(),
        foregroundColor: style.accent,
        backgroundColor: style.light ? Colors.white : null,
        side: BorderSide(color: style.accent.withValues(alpha: 0.5), width: 1.4),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
  }
}
