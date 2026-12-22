import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/ar_renderer_repository.dart';

/// The transparent native 3D surface (Filament). Stack it ABOVE a camera preview: it draws only the model and clears to
/// transparent, so the preview shows through. It never opens a camera.
///
/// Creating this widget creates the native renderer; disposing it releases every GPU resource. Android: a transparent
/// `TextureView`; iOS: a `CAMetalLayer` view.
class ArRendererSurface extends StatelessWidget {
  const ArRendererSurface({super.key});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const SizedBox.shrink();
    if (Platform.isAndroid) {
      return const AndroidView(viewType: arRendererViewType, creationParamsCodec: StandardMessageCodec());
    }
    if (Platform.isIOS) {
      return const UiKitView(viewType: arRendererViewType, creationParamsCodec: StandardMessageCodec());
    }
    return const SizedBox.shrink();
  }
}
