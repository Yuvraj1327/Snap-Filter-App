import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snap_filter_app/features/filters/data/bundled_filters.dart';

/// Guards the 15 bundled filters against the automatic-placement work: they must keep their built-in
/// layout (no `placement`), their hand-tuned fits and their exact picture files. The fixture lists
/// every bundled overlay and thumbnail with its size and an FNV-1a 64 hash, taken from the committed
/// files; regenerate it only when a bundled picture is deliberately changed.
int _fnv1a64(List<int> bytes) {
  var h = 0xcbf29ce484222325;
  for (final b in bytes) {
    h ^= b;
    h *= 0x100000001b3; // wraps at 64 bits on the Dart VM
  }
  return h;
}

String _hex64(int v) =>
    ((v >> 32) & 0xffffffff).toRadixString(16).padLeft(8, '0') + (v & 0xffffffff).toRadixString(16).padLeft(8, '0');

void main() {
  test('there are exactly the 15 bundled filters: 10 hairstyles then 5 beards', () {
    expect(bundledFilters, hasLength(15));
    expect(bundledFilters.take(10).every((f) => !f.isBeard), isTrue);
    expect(bundledFilters.skip(10).every((f) => f.isBeard), isTrue);
    expect(bundledFilters.map((f) => f.slug).toSet(), hasLength(15));
  });

  test('bundled filters carry no automatic placement, so the legacy layout and hand-tuned fits apply', () {
    for (final f in bundledFilters) {
      final ar = f.toArFilter();
      expect(ar.placement, isNull, reason: f.slug);
      expect(f.toSummary().placement, isNull, reason: f.slug);
    }
    final fits = {for (final f in bundledFilters) if (f.fit != null) f.slug: f.fit!.edge};
    expect(fits, {'wavy_medium': 0.62, 'long_layered': 1.12});
  });

  test('every bundled picture and thumbnail is byte-for-byte what was shipped', () {
    final lines = File('test/fixtures/bundled_filter_assets.txt').readAsLinesSync().where((l) => l.isNotEmpty).toList();
    expect(lines, hasLength(30), reason: '15 overlays + 15 thumbnails');
    final expectedPaths = {
      for (final f in bundledFilters) ...[f.assetPath, f.thumbnailAssetPath],
    };
    expect(lines.map((l) => l.split(' ').first).toSet(), expectedPaths);
    for (final line in lines) {
      final parts = line.split(' ');
      final bytes = File(parts[0]).readAsBytesSync();
      expect(bytes.length, int.parse(parts[1]), reason: '${parts[0]} size');
      expect(_hex64(_fnv1a64(bytes)), parts[2], reason: '${parts[0]} content');
    }
  });
}
