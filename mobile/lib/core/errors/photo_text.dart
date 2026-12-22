import '../../features/camera/application/camera_state.dart';
import '../../features/gallery/domain/photo_models.dart';
import '../../l10n/generated/app_localizations.dart';

/// What the user was doing when a photo operation failed (wording differs).
enum PhotoOperation { save, pick, openPhotosApp }

/// Localized text for a [PhotoFailure]. The failure's own `message` is English
/// diagnostics for logs and is never shown.
String photoFailureText(AppLocalizations l10n, PhotoFailure failure, PhotoOperation op) {
  return switch (failure.kind) {
    PhotoFailureKind.permissionDenied =>
      op == PhotoOperation.pick ? l10n.photoAccessPick : l10n.photoAccessSave,
    PhotoFailureKind.storageFull => l10n.photoStorageFull,
    PhotoFailureKind.invalidImage => l10n.photoInvalid,
    PhotoFailureKind.unsupportedFormat =>
      op == PhotoOperation.pick ? l10n.photoUnsupportedPick : l10n.photoUnsupportedSave,
    PhotoFailureKind.failed => switch (op) {
        PhotoOperation.save => l10n.photoSaveFailed,
        PhotoOperation.pick => l10n.photoGalleryOpenFailed,
        PhotoOperation.openPhotosApp => l10n.galleryPhotosAppFailed,
      },
  };
}

/// Localized reason a capture was not saved.
String captureFailureText(AppLocalizations l10n, CaptureOutcome outcome) {
  final photo = outcome.photoFailure;
  return switch (outcome.reason) {
    CaptureFailureReason.filterUnsupported => l10n.captureFilterUnsupported,
    CaptureFailureReason.filterNotApplied => l10n.captureFilterNotApplied,
    CaptureFailureReason.photo when photo != null =>
      photoFailureText(l10n, photo, PhotoOperation.save),
    _ => l10n.captureFailed,
  };
}

/// Localized text for a transient camera [CameraNotice].
String cameraNoticeText(AppLocalizations l10n, CameraNotice notice) {
  final name = notice.filterName ?? '';
  return switch (notice.kind) {
    CameraNoticeKind.flashUnavailable => l10n.cameraNoticeFlash,
    CameraNoticeKind.trackingUnavailable => l10n.cameraNoticeTracking,
    CameraNoticeKind.engineUnavailable => l10n.cameraNoticeEngine,
    CameraNoticeKind.snapUnavailable => l10n.cameraNoticeSnapUnavailable,
    CameraNoticeKind.customUnavailable => l10n.cameraNoticeCustomUnavailable,
    CameraNoticeKind.filterGone => l10n.cameraNoticeFilterGone(name),
    CameraNoticeKind.filterOffline => l10n.cameraNoticeFilterOffline(name),
    CameraNoticeKind.filterLoadFailed => l10n.cameraNoticeFilterLoad(name),
    CameraNoticeKind.filterApplyFailed => l10n.cameraNoticeFilterApply(name),
  };
}
