import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/face_tracking_repository.dart';

/// The live camera preview of the native tracking session (the same camera that feeds the tracker; it never opens one of its
/// own). Android: CameraX `PreviewView`; iOS: an `AVCaptureVideoPreviewLayer`.
class FaceTrackingPreview extends StatelessWidget {
  const FaceTrackingPreview({super.key});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();
    if (Platform.isAndroid) {
      return const AndroidView(
        viewType: faceTrackingViewType,
        creationParamsCodec: StandardMessageCodec(),
      );
    }
    if (Platform.isIOS) {
      return const UiKitView(
        viewType: faceTrackingViewType,
        creationParamsCodec: StandardMessageCodec(),
      );
    }
    return const SizedBox.shrink();
  }
}
