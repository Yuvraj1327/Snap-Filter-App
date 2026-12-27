import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/application/custom_ar_providers.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_bundled.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/data/custom_ar_engine.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/custom_ar/renderer/application/ar_renderer_controller.dart' show arRendererRepositoryProvider;
import 'package:snap_filter_app/features/custom_ar/renderer/domain/renderer_models.dart';
import 'package:snap_filter_app/features/gallery/application/gallery_providers.dart';
import 'package:snap_filter_app/features/gallery/application/photo_try_on_providers.dart';
import 'package:snap_filter_app/features/gallery/data/gallery_picker.dart';
import 'package:snap_filter_app/features/gallery/domain/photo_models.dart';
import 'package:snap_filter_app/features/gallery/presentation/gallery_screen.dart';
import 'package:snap_filter_app/features/gallery/presentation/photo_try_on_screen.dart';

import '../camera/camera_fakes.dart';
import '../custom_ar/prototype/custom_ar_prototype_test.dart' show realProfiles;
import '../custom_ar/renderer/fake_ar_renderer_repository.dart';
import 'gallery_test_support.dart';

class _Picker implements GalleryPicker {
  PickedPhoto? result;

  @override
  Future<PickedPhoto?> pick() async => result;
}

/// The gallery photo try-on: what the screen asks of the native renderer and what it tells the user. The renderer is a fake (no
/// physical device here), so this verifies the flow and the wording, not how the styles look on a face.
void main() {
  late FakeArRendererRepository renderer;
  late FakeGallerySaver saver;
  late Directory dir;
  late PickedPhoto photo;
  late CustomArEngine engine;

  final bundled = bundledSpecsFromFitJson((jsonDecode(File('assets/models/3d/fit.json').readAsStringSync()) as Map).cast<String, Object?>());

  setUp(() {
    renderer = FakeArRendererRepository();
    saver = FakeGallerySaver();
    dir = Directory.systemTemp.createTempSync('photo_try_on');
    final file = writeTemp(dir, 'a.jpg', jpegBytes());
    photo = PickedPhoto(path: file.path, format: ImageFormat.jpeg);
    // The renderer would have written the upright copy; the fake points at a real image so the screen can show it.
    renderer.stillResult = StillPhotoResult(path: file.path, width: 900, height: 1200, found: true);
    engine = CustomArEngine(
      renderer: renderer,
      loadProfiles: () async => realProfiles(),
      loadLibrary: () async => CustomArLibrary.merge(bundled: bundled, remote: const []),
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  List<Override> overrides({_Picker? picker}) => [
        arRendererRepositoryProvider.overrideWithValue(renderer),
        photoTryOnEngineProvider.overrideWithValue(engine),
        customArBundledProvider.overrideWith((ref) async => bundled),
        customArRemoteProvider.overrideWith((ref) async => const []),
        gallerySaverProvider.overrideWithValue(saver),
        if (picker != null) galleryPickerProvider.overrideWithValue(picker),
      ];

  Future<void> pumpTryOn(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: overrides(), child: MaterialApp(home: PhotoTryOnScreen(photo: photo))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> pick(WidgetTester tester, String id) async {
    final option = find.byKey(Key('look-option-custom3d:$id'));
    await tester.ensureVisible(option);
    await tester.pump();
    await tester.tap(option);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('finds the face once, shows the photo as a still photo and explains it is not live', (tester) async {
    await pumpTryOn(tester);
    expect(renderer.stillPaths, [photo.path]);
    expect(find.byKey(const Key('photo-try-image')), findsOneWidget);
    expect(find.byKey(const Key('photo-try-badge')), findsOneWidget);
    expect(find.text('Still photo'), findsOneWidget);
    expect(find.textContaining('does not follow movement'), findsOneWidget);
    expect(find.byKey(const Key('photo-try-look')), findsOneWidget);
    expect(find.byKey(const Key('photo-try-save')), findsOneWidget);
    expect(find.textContaining('live 3D'), findsNothing, reason: 'it never claims live 3D AR on a photo');
  });

  testWidgets('hands the photo\'s face to the renderer when it is ready (and again if the surface is recreated)', (tester) async {
    await pumpTryOn(tester);
    expect(renderer.stillPublishes, 0, reason: 'nothing can be published before the surface exists');
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 20));
    expect(renderer.stillPublishes, 1);
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 20));
    expect(renderer.stillPublishes, 2);
  });

  testWidgets('a photo with no clear face says so and offers another photo; no styles are offered', (tester) async {
    renderer.stillResult = StillPhotoResult(path: photo.path, width: 900, height: 1200, found: false);
    await pumpTryOn(tester);
    expect(find.byKey(const Key('photo-try-no-face')), findsOneWidget);
    expect(find.textContaining('could not find a clear face'), findsOneWidget);
    expect(find.byKey(const Key('photo-try-look')), findsNothing);
    expect(find.byKey(const Key('photo-try-change')), findsOneWidget);
  });

  testWidgets('where the 3D renderer is not available the photo screen says so plainly and never calls it', (tester) async {
    renderer.availabilityResult = const RendererAvailability(false, reason: 'unsupported_platform');
    await pumpTryOn(tester);
    expect(find.byKey(const Key('photo-try-unavailable')), findsOneWidget);
    expect(find.textContaining('not available on this device'), findsOneWidget);
    expect(renderer.stillPaths, isEmpty);
    expect(find.byKey(const Key('photo-try-look')), findsNothing);
  });

  testWidgets('a platform without the still tracker is "unavailable"; an unreadable photo is "failed"', (tester) async {
    renderer.stillFailure = const RendererFailure('unsupported_sdk');
    await pumpTryOn(tester);
    expect(find.byKey(const Key('photo-try-unavailable')), findsOneWidget);
  });

  testWidgets('an unreadable photo asks for a different one', (tester) async {
    renderer.stillFailure = const RendererFailure('photo_unreadable');
    await pumpTryOn(tester);
    expect(find.byKey(const Key('photo-try-failed')), findsOneWidget);
    expect(find.textContaining('could not be prepared'), findsOneWidget);
  });

  testWidgets('shows progress while the face is being found', (tester) async {
    renderer.stillGate = Completer<void>();
    await pumpTryOn(tester);
    expect(find.byKey(const Key('photo-try-checking')), findsOneWidget);
    expect(find.byKey(const Key('photo-try-look')), findsNothing);
    renderer.stillGate!.complete();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('photo-try-look')), findsOneWidget);
  });

  testWidgets('the screen keeps ONE engine (an autoDispose provider is not rebuilt on every read), so a chosen style stays chosen', (tester) async {
    // A factory, not a fixed value: this is how the real provider behaves. Without a listener it is disposed after each read and the
    // next read builds a fresh engine, which loses the chosen look (the style never appeared on the photo on a device).
    var built = 0;
    final engines = <CustomArEngine>[];
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          arRendererRepositoryProvider.overrideWithValue(renderer),
          photoTryOnEngineProvider.overrideWith((ref) {
            built++;
            final e = CustomArEngine(
              renderer: renderer,
              loadProfiles: () async => realProfiles(),
              loadLibrary: () async => CustomArLibrary.merge(bundled: bundled, remote: const []),
            );
            engines.add(e);
            ref.onDispose(() => unawaited(e.dispose()));
            return e;
          }),
          customArBundledProvider.overrideWith((ref) async => bundled),
          customArRemoteProvider.overrideWith((ref) async => const []),
          gallerySaverProvider.overrideWithValue(saver),
        ],
        child: MaterialApp(home: PhotoTryOnScreen(photo: photo)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.byKey(const Key('photo-try-look')));
    await tester.pumpAndSettle();
    await pick(tester, 'classic_short');
    await tester.pumpAndSettle();
    expect(built, 1, reason: 'one engine for the whole screen');
    expect(engines.single.active.keys, [LookSlot.hair]);
    expect({for (final p in renderer.fitted) p.id}, contains('classic_short'));
  });

  testWidgets('Preview Complete Look puts a hairstyle, a beard and a moustache on the photo at once; reset clears them', (tester) async {
    await pumpTryOn(tester);
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.byKey(const Key('photo-try-look')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('complete-look-sheet')), findsOneWidget);
    expect(find.textContaining('this photo'), findsWidgets, reason: 'the sheet talks about the photo, not the camera');

    await pick(tester, 'classic_short');
    await pick(tester, 'goatee');
    await pick(tester, 'mustache');
    expect({for (final p in renderer.fitted) p.id}, containsAll(['classic_short', 'goatee', 'mustache']));
    expect(engine.active.keys, containsAll([LookSlot.hair, LookSlot.beard, LookSlot.moustache]));

    await tester.tap(find.byKey(const Key('look-reset')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(engine.active, isEmpty);
    expect(renderer.slotUnloads, contains(null));
  });

  testWidgets('a beard that already has a moustache is never drawn with a second one', (tester) async {
    await pumpTryOn(tester);
    renderer.pushReady();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.byKey(const Key('photo-try-look')));
    await tester.pumpAndSettle();
    await pick(tester, 'mustache');
    await pick(tester, 'full_beard');
    expect(engine.active.keys, contains(LookSlot.beard));
    expect(engine.active.keys, isNot(contains(LookSlot.moustache)));
    expect(find.textContaining('moustache'), findsWidgets);
  });

  testWidgets('Save preview composes the PHOTO with the overlay and saves it as a new picture', (tester) async {
    await pumpTryOn(tester);
    await tester.tap(find.byKey(const Key('photo-try-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(renderer.compositeBackgrounds, [renderer.stillResult.path]);
    expect(saver.saved, [renderer.compositeResult.path]);
    expect(find.text('Preview saved to your photos.'), findsOneWidget);
    expect(File(photo.path).existsSync(), isTrue, reason: 'the user\'s original photo is never touched');
  });

  testWidgets('a failed save says so and the screen stays usable', (tester) async {
    saver.failure = const PhotoFailure(PhotoFailureKind.failed, 'x');
    await pumpTryOn(tester);
    await tester.tap(find.byKey(const Key('photo-try-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(saver.saved, isEmpty);
    expect(find.byKey(const Key('photo-try-save')), findsOneWidget);
  });

  group('Gallery screen', () {
    Future<void> pumpGallery(WidgetTester tester, _Picker picker) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(overrides: overrides(picker: picker), child: const MaterialApp(home: GalleryScreen())));
    }

    testWidgets('explains that photos can be tried on, keeps Choose from gallery and Open photos app', (tester) async {
      await pumpGallery(tester, _Picker());
      expect(find.textContaining('try hairstyles, beards and moustaches'), findsOneWidget);
      expect(find.text('Choose from gallery'), findsOneWidget);
      expect(find.text('Open photos app'), findsOneWidget);
      expect(find.byKey(const Key('gallery-try-on')), findsNothing, reason: 'nothing to try on before a photo is chosen');
    });

    testWidgets('after choosing a photo, "Try hairstyles & beards" opens the try-on for that photo', (tester) async {
      final picker = _Picker()..result = photo;
      await pumpGallery(tester, picker);
      await tester.tap(find.text('Choose from gallery'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('gallery-try-on')), findsOneWidget);
      expect(find.text('Choose from gallery'), findsOneWidget, reason: 'the existing controls stay');
      expect(find.text('Open photos app'), findsOneWidget);
      await tester.tap(find.byKey(const Key('gallery-try-on')));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoTryOnScreen), findsOneWidget);
      expect(renderer.stillPaths, [photo.path]);
    });
  });
}
