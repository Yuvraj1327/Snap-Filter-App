import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/gallery/data/image_validator.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';

import 'gallery_test_support.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('validator_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('sniffImageFormat', () {
    test('recognises formats by content, not by extension', () {
      expect(sniffImageFormat(jpegBytes()), ImageFormat.jpeg);
      expect(sniffImageFormat(pngBytes()), ImageFormat.png);
      expect(sniffImageFormat('RIFF\x00\x00\x00\x00WEBPVP8 '.codeUnits), ImageFormat.webp);
      expect(sniffImageFormat('GIF89a......'.codeUnits), ImageFormat.gif);
      expect(sniffImageFormat([0, 0, 0, 24, ...'ftypheic'.codeUnits]), ImageFormat.heic);
    });

    test('rejects videos, documents and junk', () {
      expect(sniffImageFormat([0, 0, 0, 24, ...'ftypmp42'.codeUnits]), isNull, reason: 'MP4 video');
      expect(sniffImageFormat('%PDF-1.7'.codeUnits), isNull);
      expect(sniffImageFormat(const []), isNull);
      expect(sniffImageFormat(const [1, 2, 3]), isNull);
    });
  });

  group('validateImageFile', () {
    test('accepts a complete JPEG and PNG', () async {
      expect(await validateImageFile(writeTemp(dir, 'a.jpg', jpegBytes()).path), ImageFormat.jpeg);
      expect(await validateImageFile(writeTemp(dir, 'b.png', pngBytes()).path), ImageFormat.png);
    });

    test('accepts a JPEG with trailing zero padding', () async {
      final bytes = [...jpegBytes(), 0, 0, 0];
      expect(await validateImageFile(writeTemp(dir, 'pad.jpg', bytes).path), ImageFormat.jpeg);
    });

    test('rejects a truncated JPEG (interrupted capture)', () async {
      final full = jpegBytes();
      final file = writeTemp(dir, 'cut.jpg', full.sublist(0, full.length - 30));
      await expectLater(
        validateImageFile(file.path),
        throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.invalidImage)),
      );
    });

    test('rejects a truncated PNG', () async {
      final full = pngBytes();
      final file = writeTemp(dir, 'cut.png', full.sublist(0, full.length - 20));
      await expectLater(validateImageFile(file.path), throwsA(isA<PhotoFailure>()));
    });

    test('rejects a missing file', () async {
      await expectLater(
        validateImageFile('${dir.path}/nope.jpg'),
        throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.invalidImage)),
      );
    });

    test('rejects an empty file', () async {
      await expectLater(validateImageFile(writeTemp(dir, 'e.jpg', const []).path), throwsA(isA<PhotoFailure>()));
    });

    test('rejects other formats even if named .jpg', () async {
      final file = writeTemp(dir, 'fake.jpg', [...'GIF89a'.codeUnits, ...List.filled(40, 0)]);
      await expectLater(
        validateImageFile(file.path),
        throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.unsupportedFormat)),
      );
    });
  });
}
