import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/gallery/data/gallery_saver.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';

import 'gallery_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Directory staging;
  late GalGallerySaver saver;

  // Mock of the native `gal` plugin.
  var hasAccess = true;
  var grantsAccess = true;
  String? putError; // PlatformException code
  final calls = <MethodCall>[];
  final putFileExisted = <bool>[];

  setUp(() {
    dir = Directory.systemTemp.createTempSync('saver_src');
    staging = Directory.systemTemp.createTempSync('saver_stage');
    hasAccess = true;
    grantsAccess = true;
    putError = null;
    calls.clear();
    putFileExisted.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('gal'),
      (call) async {
        calls.add(call);
        switch (call.method) {
          case 'hasAccess':
            return hasAccess;
          case 'requestAccess':
            return hasAccess || grantsAccess;
          case 'putImage':
            putFileExisted.add(File(call.arguments['path'] as String).existsSync());
            if (putError != null) throw PlatformException(code: putError!, message: 'x');
            return null;
          case 'open':
            return null;
        }
        return null;
      },
    );
    saver = GalGallerySaver(
      tempDirectory: () async => staging,
      clock: () => DateTime(2026, 12, 10, 9, 5, 7, 42),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('gal'), null);
    dir.deleteSync(recursive: true);
    staging.deleteSync(recursive: true);
  });

  Iterable<MethodCall> puts() => calls.where((c) => c.method == 'putImage');

  test('saves a JPEG into the app album with a descriptive unique name', () async {
    final src = writeTemp(dir, 'raw.jpg', jpegBytes());
    final saved = await saver.save(src.path);
    expect(saved.name, matches(RegExp(r'^SnapFilter_20261210_090507_042\d+\.jpg$')));
    expect(saved.album, 'Snap Filter App');
    final put = puts().single;
    expect(put.arguments['album'], 'Snap Filter App');
    expect((put.arguments['path'] as String).endsWith(saved.name), isTrue);
    expect(putFileExisted.single, isTrue, reason: 'the file must exist when the plugin reads it');
  });

  test('keeps the caller\'s file and removes the staged copy', () async {
    final src = writeTemp(dir, 'raw.jpg', jpegBytes());
    await saver.save(src.path);
    expect(src.existsSync(), isTrue);
    expect(staging.listSync(), isEmpty);
  });

  test('two saves at the same instant never collide', () async {
    final src = writeTemp(dir, 'raw.jpg', jpegBytes());
    final a = await saver.save(src.path);
    final b = await saver.save(src.path);
    expect(a.name, isNot(b.name));
  });

  test('PNG keeps its format', () async {
    final saved = await saver.save(writeTemp(dir, 'x.png', pngBytes()).path);
    expect(saved.name.endsWith('.png'), isTrue);
  });

  test('asks for access when it is missing, then saves', () async {
    hasAccess = false;
    grantsAccess = true;
    await saver.save(writeTemp(dir, 'raw.jpg', jpegBytes()).path);
    expect(calls.map((c) => c.method), containsAllInOrder(['hasAccess', 'requestAccess', 'putImage']));
  });

  test('permission refused: PhotoFailure that points to Settings, nothing written', () async {
    hasAccess = false;
    grantsAccess = false;
    await expectLater(
      saver.save(writeTemp(dir, 'raw.jpg', jpegBytes()).path),
      throwsA(isA<PhotoFailure>()
          .having((e) => e.kind, 'kind', PhotoFailureKind.permissionDenied)
          .having((e) => e.needsSettings, 'needsSettings', isTrue)),
    );
    expect(puts(), isEmpty);
  });

  test('access revoked between check and write maps to permissionDenied', () async {
    putError = 'ACCESS_DENIED';
    await expectLater(
      saver.save(writeTemp(dir, 'raw.jpg', jpegBytes()).path),
      throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.permissionDenied)),
    );
    expect(staging.listSync(), isEmpty, reason: 'staged copy removed even on failure');
  });

  test('storage full maps to storageFull', () async {
    putError = 'NOT_ENOUGH_SPACE';
    await expectLater(
      saver.save(writeTemp(dir, 'raw.jpg', jpegBytes()).path),
      throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.storageFull)),
    );
  });

  test('unsupported format and unknown errors are mapped', () async {
    putError = 'NOT_SUPPORTED_FORMAT';
    await expectLater(
      saver.save(writeTemp(dir, 'raw.jpg', jpegBytes()).path),
      throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.unsupportedFormat)),
    );
    putError = 'UNEXPECTED';
    await expectLater(
      saver.save(writeTemp(dir, 'raw.jpg', jpegBytes()).path),
      throwsA(isA<PhotoFailure>().having((e) => e.kind, 'kind', PhotoFailureKind.failed)),
    );
  });

  test('a truncated or missing image is rejected before touching the gallery', () async {
    final full = jpegBytes();
    await expectLater(
      saver.save(writeTemp(dir, 'cut.jpg', full.sublist(0, full.length - 30)).path),
      throwsA(isA<PhotoFailure>()),
    );
    await expectLater(saver.save('${dir.path}/missing.jpg'), throwsA(isA<PhotoFailure>()));
    expect(calls, isEmpty);
  });

  test('openGallery asks the plugin to open the photos app', () async {
    await saver.openGallery();
    expect(calls.single.method, 'open');
  });
}
