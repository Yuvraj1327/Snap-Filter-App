import '../domain/ar_models.dart';
import '../domain/camera_models.dart';
import '../domain/face_models.dart';
import '../../gallery/domain/photo_models.dart';

enum CameraPhase {
  /// Opening the camera (also after returning from the background).
  initializing,
  ready,

  /// Access refused; the UI offers Allow / Open settings.
  permissionDenied,
  permissionRestricted,
  noCamera,

  /// Any other failure; the UI offers Try again.
  error,

  /// App is in the background; camera is released.
  paused,
}

/// Which engine runs the camera right now.
enum CameraBackend {
  /// Flutter `camera` plugin + ML Kit tracking + the free 2D overlay engine (also the fallback).
  overlay,

  /// Snap Camera Kit: it owns the camera and renders Lenses natively.
  cameraKit,

  /// The app's own offline 3D engine (MediaPipe tracking + Filament rendering, phase 4 prototype). It owns the camera like Camera
  /// Kit does, but shares no code, state or filters with it.
  custom3d,
}

class CameraState {
  const CameraState({
    this.backend = CameraBackend.overlay,
    this.phase = CameraPhase.initializing,
    this.facing = CameraFacing.front,
    this.flash = CameraFlash.off,
    this.supportsFlash = false,
    this.canSwitch = false,
    this.previewAspectRatio = 0.75,
    this.capturing = false,
    this.switching = false,
    this.trackingActive = false,
    this.trackingStatus = FaceTrackingStatus.idle,
    this.faceFrame = FaceFrame.empty,
    this.activeFilter,
    this.debugOverlay = false,
    this.loadingFilterId,
    this.notice,
    this.lastSavedName,
    this.kitAvailable = false,
    this.customAvailable = false,
    this.customActiveIds = const {},
  });

  final CameraBackend backend;
  final CameraPhase phase;
  final CameraFacing facing;
  final CameraFlash flash;
  final bool supportsFlash;
  final bool canSwitch;
  final double previewAspectRatio;
  final bool capturing;
  final bool switching;

  /// Frames are being analysed for faces.
  final bool trackingActive;
  final FaceTrackingStatus trackingStatus;
  final FaceFrame faceFrame;
  final ArFilter? activeFilter;
  final bool debugOverlay;

  /// Filter whose asset is downloading / being applied right now.
  final String? loadingFilterId;

  /// Transient problem to tell the user about while ready (flash, filter, tracking).
  /// Language-neutral: the screen turns it into text. The failure phases
  /// (permission, no camera, error) need no notice, since the phase says it all.
  final CameraNotice? notice;

  /// Name of the most recent photo saved to the gallery.
  final String? lastSavedName;

  /// Camera Kit can run on this device (configured and not failed): the camera may then offer the 2D / Snap AR switch.
  final bool kitAvailable;

  /// The custom 3D engine can run on this device (native tracking + renderer present): the camera may offer its source chip.
  final bool customAvailable;

  /// Custom 3D filters that are on right now (at most one hairstyle and one beard). [activeFilter] is the one chosen last.
  final Set<String> customActiveIds;

  bool get isReady => phase == CameraPhase.ready;

  CameraState copyWith({
    CameraBackend? backend,
    CameraPhase? phase,
    CameraFacing? facing,
    CameraFlash? flash,
    bool? supportsFlash,
    bool? canSwitch,
    double? previewAspectRatio,
    bool? capturing,
    bool? switching,
    bool? trackingActive,
    FaceTrackingStatus? trackingStatus,
    FaceFrame? faceFrame,
    ArFilter? activeFilter,
    bool clearFilter = false,
    String? loadingFilterId,
    bool clearLoadingFilter = false,
    bool? debugOverlay,
    CameraNotice? notice,
    bool clearMessage = false,
    String? lastSavedName,
    bool? kitAvailable,
    bool? customAvailable,
    Set<String>? customActiveIds,
  }) =>
      CameraState(
        backend: backend ?? this.backend,
        phase: phase ?? this.phase,
        facing: facing ?? this.facing,
        flash: flash ?? this.flash,
        supportsFlash: supportsFlash ?? this.supportsFlash,
        canSwitch: canSwitch ?? this.canSwitch,
        previewAspectRatio: previewAspectRatio ?? this.previewAspectRatio,
        capturing: capturing ?? this.capturing,
        switching: switching ?? this.switching,
        trackingActive: trackingActive ?? this.trackingActive,
        trackingStatus: trackingStatus ?? this.trackingStatus,
        faceFrame: faceFrame ?? this.faceFrame,
        activeFilter: clearFilter ? null : (activeFilter ?? this.activeFilter),
        debugOverlay: debugOverlay ?? this.debugOverlay,
        loadingFilterId: clearLoadingFilter ? null : (loadingFilterId ?? this.loadingFilterId),
        notice: clearMessage ? null : (notice ?? this.notice),
        lastSavedName: lastSavedName ?? this.lastSavedName,
        kitAvailable: kitAvailable ?? this.kitAvailable,
        customAvailable: customAvailable ?? this.customAvailable,
        customActiveIds: clearFilter ? const {} : (customActiveIds ?? this.customActiveIds),
      );
}

enum CameraNoticeKind {
  flashUnavailable,
  trackingUnavailable,
  engineUnavailable,

  /// A Snap / 3D Lens was requested but Camera Kit cannot run here (the 2D camera is open instead).
  snapUnavailable,

  /// A custom 3D filter was requested but the custom engine cannot run here (the 2D camera stays open).
  customUnavailable,
  filterGone,
  filterOffline,
  filterLoadFailed,
  filterApplyFailed,
}

/// A transient camera problem. [filterName] is set for the filter-related kinds.
class CameraNotice {
  const CameraNotice(this.kind, {this.filterName});

  final CameraNoticeKind kind;
  final String? filterName;
}

/// Why a capture did not produce a saved photo.
enum CaptureFailureReason {
  /// Camera or unexpected error.
  failed,

  /// A filter is active but the engine cannot bake it into a photo yet.
  filterUnsupported,

  /// The engine returned the plain camera image instead of a composite.
  filterNotApplied,

  /// Processing or saving failed; see [CaptureOutcome.photoFailure].
  photo,
}

/// Result of pressing the shutter.
class CaptureOutcome {
  const CaptureOutcome.saved(String this.savedName)
      : reason = null,
        photoFailure = null;

  const CaptureOutcome.failed(CaptureFailureReason this.reason, {this.photoFailure})
      : savedName = null;

  /// File name in the gallery when saved.
  final String? savedName;

  /// Why nothing was saved.
  final CaptureFailureReason? reason;

  /// Set when [reason] is [CaptureFailureReason.photo].
  final PhotoFailure? photoFailure;

  /// The fix is in system settings (permission permanently refused).
  bool get needsSettings => photoFailure?.needsSettings ?? false;

  bool get isSaved => savedName != null;
}
