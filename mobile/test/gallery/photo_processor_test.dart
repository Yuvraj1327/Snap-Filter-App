import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snap_filter_app/features/gallery/data/photo_processor.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';

import 'gallery_test_support.dart';

void main() {
  group('normalizeBytes', () {
    test('back camera, already upright: nothing to do', () {
      expect(normalizeBytes(jpegBytes(), mirror: false), isNull);
      expect(normalizeBytes(jpegBytes(exifOrientation: 1), mirror: false), isNull);
    });

    test('front camera: mirrored so the photo matches the preview', () {
      final out = normalizeBytes(jpegBytes(), mirror: true)!;
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 4);
      expect(isBlue(decoded.getPixel(0, 0)), isTrue, reason: 'left was red, now blue');
      expect(isRed(decoded.getPixel(3, 0)), isTrue);
    });

    test('EXIF rotation is baked in: the saved file is upright and has no rotation tag', () {
      // Orientation 6 = needs a 90 degree clockwise turn: a 4x2 file displays as 2x4.
      final out = normalizeBytes(jpegBytes(exifOrientation: 6), mirror: false)!;
      final decoded = img.decodeJpg(out)!;
      expect((decoded.width, decoded.height), (2, 4));
      final orientation = img.decodeJpgExif(out)?.imageIfd.orientation;
      expect(orientation == null || orientation == 1, isTrue);
    });

    test('rotation and mirroring combine', () {
      final out = normalizeBytes(jpegBytes(exifOrientation: 6), mirror: true)!;
      final decoded = img.decodeJpg(out)!;
      expect((decoded.width, decoded.height), (2, 4));
    });

    test('output is a valid JPEG', () {
      final out = normalizeBytes(jpegBytes(), mirror: true)!;
      expect(out.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
      expect(out[out.length - 2], 0xFF);
      expect(out.last, 0xD9);
    });

    test('undecodable data is reported, not swallowed', () {
      expect(
        () => normalizeBytes(Uint8List.fromList(List.filled(64, 7)), mirror: true),
        throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.invalidImage)),
      );
    });
  });

  group('PhotoProcessor.normalize (files)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('processor_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('returns the same path when nothing needs changing', () async {
      final raw = writeTemp(dir, 'raw.jpg', jpegBytes());
      expect(await const PhotoProcessor().normalize(raw.path, mirror: false), raw.path);
    });

    test('writes a new file for a mirrored photo and leaves the original alone', () async {
      final raw = writeTemp(dir, 'raw.jpg', jpegBytes());
      final out = await const PhotoProcessor().normalize(raw.path, mirror: true);
      expect(out, isNot(raw.path));
      expect(File(out).existsSync(), isTrue);
      expect(raw.existsSync(), isTrue);
      expect(img.decodeJpg(File(out).readAsBytesSync()), isNotNull);
    });

    test('a corrupt file is a PhotoFailure', () async {
      final raw = writeTemp(dir, 'bad.jpg', List.filled(64, 3));
      await expectLater(const PhotoProcessor().normalize(raw.path, mirror: true), throwsA(isA<PhotoFailure>()));
    });
  });
}
