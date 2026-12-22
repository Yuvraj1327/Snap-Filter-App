import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/filters/application/preview_image_providers.dart';
import 'package:snap_filter_app/features/filters/data/preview_image_store.dart';
import 'package:snap_filter_app/features/filters/presentation/filter_preview_image.dart';

const _url = 'https://x.supabase.co/storage/v1/object/sign/filter-previews/f1/thumbnail-aa.webp?token=T';
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

void main() {
  late Directory dir;
  late File picture;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('preview_widget');
    picture = File('${dir.path}/p.png')..writeAsBytesSync(_png);
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  Widget host(PreviewImageStore store, {String? asset, String? url}) => ProviderScope(
        overrides: [previewImageStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          home: SizedBox(
            width: 100,
            height: 100,
            child: FilterPreviewImage(asset: asset, url: url, placeholder: const Icon(Icons.face, key: Key('placeholder'))),
          ),
        ),
      );

  testWidgets('no picture at all: the placeholder, and the store is never asked', (tester) async {
    final store = InMemoryPreviewImageStore();
    await tester.pumpWidget(host(store));
    expect(find.byKey(const Key('placeholder')), findsOneWidget);
    expect(store.requested, isEmpty);
  });

  testWidgets('a bundled picture is an asset image; the store is not involved', (tester) async {
    final store = InMemoryPreviewImageStore();
    await tester.pumpWidget(host(store, asset: 'assets/models/previews/classic_short.webp', url: _url));
    final provider = tester.widget<Image>(find.byType(Image)).image;
    final asset = provider is ResizeImage ? provider.imageProvider : provider; // decoded at display size
    expect(asset, isA<AssetImage>());
    expect((asset as AssetImage).assetName, 'assets/models/previews/classic_short.webp');
    expect(store.requested, isEmpty);
  });

  testWidgets('a missing asset falls back to the placeholder instead of a red error', (tester) async {
    await tester.pumpWidget(host(InMemoryPreviewImageStore(), asset: 'assets/models/previews/nope.webp'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('placeholder')), findsOneWidget);
  });

  testWidgets('a downloaded picture: placeholder first, never blocking, then the picture from the device', (tester) async {
    final store = InMemoryPreviewImageStore({previewCacheKey(_url): picture});
    await tester.pumpWidget(host(store, url: _url));
    expect(find.byKey(const Key('placeholder')), findsOneWidget, reason: 'shown while the file is being found');
    await tester.pump();
    final provider = tester.widget<Image>(find.byType(Image)).image as ResizeImage;
    expect(provider.imageProvider, isA<FileImage>());
    expect(store.requested, [_url]);
  });

  testWidgets('a picture already on the device shows at once, with no second request', (tester) async {
    final store = InMemoryPreviewImageStore({previewCacheKey(_url): picture});
    await tester.pumpWidget(host(store, url: _url));
    await tester.pump();
    await tester.pumpWidget(host(store, url: _url.replaceFirst('token=T', 'token=NEW')));
    expect(find.byType(Image), findsOneWidget);
    expect(find.byKey(const Key('placeholder')), findsNothing);
    expect(store.requested, hasLength(1), reason: 'the new signature of the same picture is not fetched again');
  });

  testWidgets('offline and never downloaded: the placeholder stays, nothing throws', (tester) async {
    await tester.pumpWidget(host(InMemoryPreviewImageStore(), url: _url));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('placeholder')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
