import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/photo_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/messages.dart';
import '../../../shared/widgets/state_views.dart';
import '../../../theme/app_spacing.dart';
import '../application/gallery_providers.dart';
import '../domain/photo_models.dart';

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
    return Scaffold(
      appBar: AppBar(title: Text(l10n.galleryTitle)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: failure != null
                  ? _FailureView(failure: failure)
                  : _photo == null
                      ? EmptyState(
                          icon: Icons.photo_library_outlined,
                          title: l10n.galleryNoPhoto,
                          message: l10n.galleryNoPhotoBody(galleryAlbumLabel),
                        )
                      : Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: InteractiveViewer(
                            child: Image.file(
                              File(_photo!.path),
                              key: const Key('picked-photo'),
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => EmptyState(
                                icon: Icons.broken_image_outlined,
                                title: l10n.galleryCannotShow,
                                message: l10n.galleryTryDifferent,
                              ),
                            ),
                          ),
                        ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                children: [
                  AppButton(
                    label: l10n.galleryChoose,
                    loading: _busy,
                    onPressed: _pick,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppButton(
                    label: l10n.galleryOpenPhotos,
                    style: AppButtonStyle.secondary,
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
const String galleryAlbumLabel = 'Snap Filter App';

class _FailureView extends StatelessWidget {
  const _FailureView({required this.failure});

  final PhotoFailure failure;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return EmptyState(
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
