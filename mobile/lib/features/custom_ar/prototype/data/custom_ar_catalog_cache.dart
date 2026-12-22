import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../../models/filter_models.dart';
import '../domain/custom_ar_catalog.dart';

/// The last list of downloadable 3D filters the catalogue returned, so Explore and the camera can still offer the models that are
/// already on the device when there is no connection. Thumbnails are signed URLs that expire, so they are not kept: offline cards
/// show a placeholder instead.
abstract interface class CustomArCatalogCache {
  Future<List<CustomArFilterSpec>> read();

  Future<void> write(List<CustomArFilterSpec> specs);
}

class InMemoryCustomArCatalogCache implements CustomArCatalogCache {
  List<CustomArFilterSpec> _specs = const [];

  @override
  Future<List<CustomArFilterSpec>> read() async => _specs;

  @override
  Future<void> write(List<CustomArFilterSpec> specs) async => _specs = List.of(specs);
}

class SharedPreferencesCustomArCatalogCache implements CustomArCatalogCache {
  static const key = 'custom_ar_catalog_v1';

  @override
  Future<List<CustomArFilterSpec>> read() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(key);
      if (raw == null) return const [];
      final out = <CustomArFilterSpec>[];
      for (final e in jsonDecode(raw) as List<dynamic>) {
        if (e is! Map) continue;
        final info = CustomModelInfo.tryParse(e['model']);
        final id = e['id'];
        final name = e['name'];
        if (info == null || id is! String || name is! String) continue;
        final spec = CustomArFilterSpec.fromSummary(FilterSummary(
          id: id,
          name: name,
          categoryId: '',
          categoryName: e['kind'] == 'beard' ? 'Beards' : 'Hairstyles',
          description: null,
          thumbnailUrl: null,
          sortOrder: 0,
          updatedAt: null,
          provider: 'custom_3d',
          kind: e['kind'] as String?,
          model: info,
        ));
        if (spec != null) out.add(spec);
      }
      return out;
    } on Object {
      return const []; // a damaged cache is simply empty
    }
  }

  @override
  Future<void> write(List<CustomArFilterSpec> specs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode([
        for (final s in specs)
          if (s.model != null)
            {
              'id': s.summaryId,
              'name': s.name,
              'kind': s.kind.name,
              'model': {'sha256': s.model!.sha256, 'bytes': s.model!.bytes, 'triangles': s.model!.triangles, 'fit': s.model!.fit},
            },
      ]),
    );
  }
}
