import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/gallery/application/gallery_providers.dart';
import 'package:snap_filter_app/features/gallery/data/gallery_picker.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';
import 'package:snap_filter_app/features/gallery/presentation/gallery_screen.dart';

import '../camera/camera_fakes.dart';
import 'gallery_test_support.dart';

class _FakePicker implements GalleryPicker {
  PickedPhoto? result;
  Object? error;
  int calls = 0;

  @override
  Future<PickedPhoto?> pick() async {
    calls++;
    if (error != null) throw error!;
    return result;
  }
}

void main() {
  late _FakePicker picker;
  late FakeGallerySaver saver;
  late Directory dir;

  setUp(() {
    picker = _FakePicker();
    saver = FakeGallerySaver();
    dir = Directory.systemTemp.createTempSync('gallery_screen');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(ProviderScope(
        overrides: [
          galleryPickerProvider.overrideWithValue(picker),
          gallerySaverProvider.overrideWithValue(saver),
        ],
        child: const MaterialApp(home: GalleryScreen()),
      ));

  testWidgets('starts with an empty state that explains where photos are saved', (tester) async {
    await pump(tester);
    expect(find.text('No photo selected'), findsOneWidget);
    expect(find.textContaining('Snap Filter App'), findsOneWidget);
    expect(find.byKey(const Key('picked-photo')), findsNothing);
  });

  testWidgets('shows the chosen photo', (tester) async {
    picker.result = PickedPhoto(path: writeTemp(dir, 'a.jpg', jpegBytes()).path, format: ImageFormat.jpeg);
    await pump(tester);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('picked-photo')), findsOneWidget);
    expect(find.text('No photo selected'), findsNothing);
  });

  testWidgets('dismissing the picker changes nothing', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    await tester.pump();
    expect(picker.calls, 1);
    expect(find.text('No photo selected'), findsOneWidget);
  });

  testWidgets('denied access explains and offers Open settings', (tester) async {
    picker.error = const PhotoFailure(PhotoFailureKind.permissionDenied, 'Allow photo access in Settings.');
    await pump(tester);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Photo access is off'), findsOneWidget);
    expect(find.text('Allow photo access in Settings to choose a picture from your gallery.'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
  });

  testWidgets('an unsupported file is explained without a Settings button', (tester) async {
    picker.error = const PhotoFailure(PhotoFailureKind.unsupportedFormat, 'That file type is not supported.');
    await pump(tester);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Unsupported file'), findsOneWidget);
    expect(find.text('Open settings'), findsNothing);
  });

  testWidgets('a later successful pick clears an earlier error', (tester) async {
    picker.error = const PhotoFailure(PhotoFailureKind.unsupportedFormat, 'Nope.');
    await pump(tester);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    await tester.pump();
    picker.error = null;
    picker.result = PickedPhoto(path: writeTemp(dir, 'a.jpg', jpegBytes()).path, format: ImageFormat.jpeg);
    await tester.tap(find.text('Choose from gallery'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Unsupported file'), findsNothing);
    expect(find.byKey(const Key('picked-photo')), findsOneWidget);
  });

  testWidgets('Open photos app opens the system gallery', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Open photos app'));
    await tester.pump();
    expect(saver.opened, 1);
  });
}
