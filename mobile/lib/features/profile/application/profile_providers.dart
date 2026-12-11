import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/profile_photo_picker.dart';

/// Picks and prepares a profile picture. Replaced with a fake in tests.
final profilePhotoPickerProvider = Provider<ProfilePhotoPicker>((ref) => ImagePickerProfilePhotoPicker());
