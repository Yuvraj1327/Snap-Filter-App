import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/preview_image_store.dart';

/// Where the human preview pictures of the 3D filters are kept on the device (overridden in tests).
final previewImageStoreProvider = Provider<PreviewImageStore>((ref) => DiskPreviewImageStore());
