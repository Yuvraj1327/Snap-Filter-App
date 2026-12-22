import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/core/network/api_client.dart';
import 'package:snap_filter_app/features/custom_ar/prototype/domain/custom_ar_catalog.dart';
import 'package:snap_filter_app/features/filters/application/explore_providers.dart';
import 'package:snap_filter_app/features/filters/data/bundled_filters.dart';
import 'package:snap_filter_app/features/filters/data/filter_repository.dart';
import 'package:snap_filter_app/features/filters/domain/explore_filter.dart';
import 'package:snap_filter_app/models/filter_models.dart';

import '../support/fakes.dart';

Map<String, dynamic> customJson(String id, String name, {String kind = 'hair', Object? model = 'ok'}) => {
      'id': id,
      'name': name,
      'description': null,
      'category_id': 'c3d',
      'category_name': kind == 'hair' ? 'Hairstyles' : 'Beards',
      'thumbnail_url': 'https://s/$id.jpg',
      'sort_order': 0,
      'updated_at': '2026-12-01T10:00:00Z',
      'provider': 'custom_3d',
      'kind': kind,
      if (model == 'ok')
        'model': {
          'sha256': 'd' * 64,
          'bytes': 5000,
          'triangles': 20000,
          'fit': {'kind': kind, 'offsetCm': [0.0, 2.7, -4.2]},
        }
      else
        'model': ?model,
    };

Map<String, dynamic> twoDJson(String id) => {
      'id': id,
      'name': 'Wave $id',
      'description': null,
      'category_id': 'c2',
      'category_name': 'Hair Styles',
      'thumbnail_url': null,
      'sort_order': 0,
      'updated_at': null,
    };

Map<String, dynamic> page(List<Map<String, dynamic>> items) => {'items': items, 'total': items.length, 'page': 1, 'page_size': 100};

FilterSummary two(String id, String category) => FilterSummary(
      id: id,
      name: 'Wave $id',
      description: null,
      categoryId: 'c',
      categoryName: category,
      thumbnailUrl: null,
      sortOrder: 0,
      updatedAt: null,
    );

void main() {
  group('the Explore library with 3D models', () {
    final hair = CustomArFilterSpec.fromSummary(FilterSummary.fromJson(customJson('h1', 'Pompadour')))!;
    final beard = CustomArFilterSpec.fromSummary(FilterSummary.fromJson(customJson('b1', 'Van Dyke', kind: 'beard')))!;
    const bundledHair = BundledFilter(slug: 'classic_short', name: 'Classic Short', isBeard: false);

    List<ExploreFilter> build({List<CustomArFilterSpec> custom = const []}) => buildExploreLibrary(
          bundled: const [bundledHair],
          remote: [two('w', 'Hair Styles'), two('c', 'Colours')],
          cachedLenses: const [],
          kitAvailable: false,
          custom: custom,
        );

    test('every 3D model is its own entry: name, thumbnail, category, type, and an arFilter the custom engine owns', () {
      final lib = build(custom: [CustomArCatalog.classicShort, hair, beard]);
      final p = lib.firstWhere((f) => f.key == '3d:h1');
      expect(p.name, 'Pompadour');
      expect(p.source, FilterSource.custom3d);
      expect(p.category, LookCategory.hairstyles);
      expect(p.categoryName, 'Hairstyles');
      expect(p.thumbnailUrl, 'https://s/h1.jpg');
      expect(p.arFilter.id, 'custom3d:h1');
      expect(p.source.typeLabel, '3D model');
      expect(p.source.label, '3D AR');
      expect(p.source.usesCustomEngine, isTrue);
      expect(p.source.usesCameraKit, isFalse);
      expect(lib.firstWhere((f) => f.key == '3d:b1').category, LookCategory.beards);
    });

    test('the 3D entries come first and are never mixed up with the 2D filters', () {
      final lib = build(custom: [hair]);
      expect(lib.first.source, FilterSource.custom3d);
      expect(lib.where((f) => f.source == FilterSource.overlay2d), isNotEmpty);
      for (final f in lib.where((f) => f.source == FilterSource.overlay2d)) {
        expect(f.arFilter.id.startsWith(customArFilterIdPrefix), isFalse);
        expect(f.source.typeLabel, '2D overlay');
      }
    });

    test('no custom engine on the device -> no 3D cards at all (every card is something that works)', () {
      expect(build().where((f) => f.source == FilterSource.custom3d), isEmpty);
    });

    test('a custom_3d summary in the remote list is never turned into a 2D card', () {
      final lib = buildExploreLibrary(
        bundled: const [],
        remote: [FilterSummary.fromJson(customJson('h1', 'Pompadour'))],
        cachedLenses: const [],
        kitAvailable: true,
      );
      expect(lib, isEmpty);
    });

    test('the tabs: All / Hairstyles / Beards / 3D AR / Legacy 2D Filters', () {
      final lib = build(custom: [hair, beard]);
      List<String> keys(ExploreTab t) => filterExplore(lib, tab: t).map((f) => f.key).toList();
      expect(keys(ExploreTab.all), hasLength(lib.length));
      expect(keys(ExploreTab.ar3d), ['3d:h1', '3d:b1']);
      expect(keys(ExploreTab.legacy2d), isNot(contains('3d:h1')));
      expect(keys(ExploreTab.legacy2d), everyElement(startsWith('2d:')));
      expect(keys(ExploreTab.beards), ['3d:b1']);
      expect(keys(ExploreTab.hairstyles), containsAll(['3d:h1', '2d:bundled-classic_short', '2d:w']));
      expect(keys(ExploreTab.snap), isEmpty);
    });

    test('search finds a 3D model by name and by the words "3D" / "model"', () {
      final lib = build(custom: [hair, beard]);
      expect(filterExplore(lib, query: 'pompadour').map((f) => f.key), ['3d:h1']);
      expect(filterExplore(lib, query: '3d beards').map((f) => f.key), ['3d:b1']);
    });
  });

  group('the catalogue keeps 3D models apart from the 2D and Snap lists', () {
    late FakeAdapter adapter;
    late FilterRepository repo;

    setUp(() {
      adapter = FakeAdapter((req) {
        final only3d = req.uri.queryParameters['provider'] == 'custom_3d';
        return jsonResponse(200, page(only3d ? [customJson('h1', 'Pompadour')] : [twoDJson('w'), customJson('h1', 'Pompadour'), customJson('bad', 'No data', model: null)]));
      });
      repo = FilterRepository(
        ApiClient(config: testConfig, tokens: FakeAuthRepository(hasSession: true), onSessionExpired: () {}, dio: Dio()..httpClientAdapter = adapter),
      );
    });

    test('filters() (2D / Snap lists, Trending) never contains a 3D model', () async {
      final list = await repo.filters();
      expect(list.map((f) => f.id), ['w']);
    });

    test('customFilters() asks the backend for custom_3d only, and drops entries without usable model data', () async {
      final list = await repo.customFilters();
      expect(adapter.requests.single.uri.queryParameters['provider'], 'custom_3d');
      expect(list.map((f) => f.id), ['h1']);
      expect(list.single.model!.sha256, 'd' * 64);
      await repo.customFilters(); // cached
      expect(adapter.requests, hasLength(1));
    });

    test('FilterSummary: custom_3d is a known provider and a model with a bad hash is read as "no model"', () {
      expect(FilterSummary.fromJson(customJson('h1', 'x')).isCustom3d, isTrue);
      expect(FilterSummary.fromJson(customJson('h1', 'x')).isLens, isFalse);
      expect(FilterSummary.fromJson(customJson('h1', 'x', model: {'sha256': 'nope', 'bytes': 1, 'fit': {}})).model, isNull);
    });
  });
}
