import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../../renderer/domain/ar_fit_profile.dart';
import '../domain/custom_ar_catalog.dart';

/// The filters that ship inside the app, read from the same `assets/models/3d/fit.json` that holds their fit profiles (one source of
/// truth: a model cannot be listed without a profile, nor have a profile without being listed).
///
/// Entries that are not usable (no profile, missing name) are skipped rather than failing the whole list.
List<CustomArFilterSpec> bundledSpecsFromFitJson(Map<String, Object?> json) {
  final models = json['models'];
  if (json['schema'] != 1 || models is! Map) return const [];
  final out = <CustomArFilterSpec>[];
  for (final e in models.entries) {
    final id = e.key;
    final v = e.value;
    if (id is! String || v is! Map) continue;
    final kind = switch (v['kind']) {
      'hair' => ArFitKind.hair,
      'beard' => ArFitKind.beard,
      _ => null,
    };
    if (kind == null) continue;
    final name = v['name'];
    final sha = v['sha256'];
    final thumb = v['thumbnail'];
    out.add(CustomArFilterSpec(
      modelId: id,
      name: name is String && name.trim().isNotEmpty ? name : _humanise(id),
      kind: kind,
      thumbnailAsset: thumb is String && thumb.startsWith('assets/') ? thumb : null,
      sha256: sha is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ? sha : null,
      tags: [for (final t in (v['tags'] as List? ?? const [])) if (t is String) t],
      slotHint: lookSlotFromName(v['slot']),
      includesMoustacheHint: v['includesMoustache'] is bool ? v['includesMoustache'] as bool : null,
    ));
  }
  return out;
}

/// `classic_short` -> `Classic Short`.
String _humanise(String id) => id.split('_').where((w) => w.isNotEmpty).map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');

/// Reads the bundled specs from the app's assets. Falls back to the two prototype filters when the file cannot be read, so the
/// custom camera never ends up with an empty list because of a damaged asset.
Future<List<CustomArFilterSpec>> loadBundledSpecs([AssetBundle? bundle]) async {
  try {
    final text = await (bundle ?? rootBundle).loadString('assets/models/3d/fit.json');
    final specs = bundledSpecsFromFitJson((jsonDecode(text) as Map).cast<String, Object?>());
    return specs.isEmpty ? CustomArCatalog.all : specs;
  } on Object {
    return CustomArCatalog.all;
  }
}
