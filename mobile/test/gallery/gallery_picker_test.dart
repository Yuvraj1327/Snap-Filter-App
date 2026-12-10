import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snap_filter_app/features/gallery/data/gallery_picker.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';

import 'gallery_test_support.dart';

class _FakeImagePicker implements ImagePicker {
  XFile? result;
  Object? error;
  ImageSource? lastSource;
  bool? lastFullMetadata;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    lastSource = source;
    lastFullMetadata = requestFullMetadata;
    if (error != null) throw error!;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory dir;
  late _FakeImagePicker fake;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('picker_test');
    fake = _FakeImagePicker();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  ImagePickerGalleryPicker picker({bool ios = false}) => ImagePickerGalleryPicker(picker: fake, isIOS: ios);

  test('opens the gallery (not the camera) without requesting broad metadata access', () async {
    fake.result = XFile(writeTemp(dir, 'a.jpg', jpegBytes()).path);
    await picker().pick();
    expect(fake.lastSource, ImageSource.gallery);
    expect(fake.lastFullMetadata, isFalse);
  });

  test('returns the chosen photo with its real format', () async {
    // Extension lies on purpose.
    fake.result = XFile(writeTemp(dir, 'image_picker_123.tmp', pngBytes()).path);
    final photo = await picker().pick();
    expect(photo!.format, ImageFormat.png);
  });

  test('dismissing the picker returns null (not an error)', () async {
    expect(await picker().pick(), isNull);
  });

  test('permission denied maps to a Settings-worthy failure', () async {
    fake.error = PlatformException(code: 'photo_access_denied');
    await expectLater(
      picker().pick(),
      throwsA(isA<PhotoFailure>()
          .having((e) => e.kind, 'kind', PhotoFailureKind.permissionDenied)
          .having((e) => e.needsSettings, 'needsSettings', isTrue)),
    );
    fake.error = PlatformException(code: 'photo_access_restricted');
    await expectLater(picker().pick(), throwsA(isA<PhotoFailure>()));
  });

  test('other platform errors become a generic failure', () async {
    fake.error = PlatformException(code: 'weird');
    await expectLater(
      picker().pick(),
      throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.failed)),
    );
  });

  test('unsupported files (video, PDF, junk) are rejected', () async {
    for (final bytes in [
      [0, 0, 0, 24, ...'ftypmp42'.codeUnits, ...List.filled(16, 0)],
      '%PDF-1.7 some pdf bytes'.codeUnits,
      List.filled(32, 9),
    ]) {
      fake.result = XFile(writeTemp(dir, 'f.jpg', bytes).path);
      await expectLater(
        picker().pick(),
        throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.unsupportedFormat)),
      );
    }
  });

  test('HEIC is accepted on iOS only', () async {
    final heic = [0, 0, 0, 24, ...'ftypheic'.codeUnits, ...List.filled(16, 0)];
    fake.result = XFile(writeTemp(dir, 'h.heic', heic).path);
    expect((await picker(ios: true).pick())!.format, ImageFormat.heic);
    await expectLater(picker(ios: false).pick(), throwsA(isA<PhotoFailure>()));
  });
}
