import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/gallery_picker.dart';
import '../data/gallery_saver.dart';
import '../data/photo_processor.dart';

final gallerySaverProvider = Provider<GallerySaver>((ref) => GalGallerySaver());
final galleryPickerProvider = Provider<GalleryPicker>((ref) => ImagePickerGalleryPicker());
final photoProcessorProvider = Provider<PhotoProcessor>((ref) => const PhotoProcessor());
