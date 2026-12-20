import 'dart:ui';

/// What kind of picture a filter is, as detected when it was uploaded.
enum PlacementKind { hair, beard }

/// Automatically generated alignment metadata of a 2D filter picture (schema v2), produced by the
/// backend from the picture's transparent bounds and silhouette. Nobody enters it by hand.
///
/// All coordinates are fractions (0..1) of the optimised, tightly cropped picture.
///
/// * [anchor]: the point of the picture that is pinned to the face: the fringe line over the middle of
///   the forehead (hair) or the top of the beard over the middle of the face.
/// * [refW]: the part of the picture's width that corresponds to the face: the opening between side
///   locks, the mass width at the fringe (`ref` = opening | mass) or the widest part of a beard (cheek).
/// * [target]: how many face-widths [refW] should span. The picture is drawn
///   `faceWidth * target / refW` wide.
/// * [profile]: beards only: the left/right edge of the beard at 8 evenly spaced rows, so the app can
///   follow the jaw line.
class FilterPlacement {
  const FilterPlacement({
    required this.kind,
    required this.aspect,
    required this.anchor,
    required this.refW,
    required this.target,
    this.ref = 'mass',
    this.style,
    this.chinY,
    this.profile = const [],
    this.confidence = 1,
  });

  final PlacementKind kind;

  /// Height / width of the picture.
  final double aspect;
  final Offset anchor;
  final double refW;
  final double target;
  final String ref;
  final String? style;
  final double? chinY;
  final List<({double x0, double x1})?> profile;
  final double confidence;

  /// Parses the backend's `placement` object. Returns null for anything that is not a usable v2
  /// placement (missing, other schema version, out-of-range numbers): the caller then keeps the app's
  /// built-in layout, so a bad record can never produce a wild overlay.
  static FilterPlacement? tryParse(Object? json) {
    if (json is! Map) return null;
    double? num_(String key) => (json[key] is num) ? (json[key] as num).toDouble() : null;
    if (json['v'] != 2) return null;
    final kind = switch (json['kind']) {
      'hair' => PlacementKind.hair,
      'beard' => PlacementKind.beard,
      _ => null,
    };
    final aspect = num_('aspect');
    final refW = num_('ref_w');
    final target = num_('target');
    final anchor = json['anchor'];
    if (kind == null || aspect == null || refW == null || target == null) return null;
    if (anchor is! List || anchor.length != 2 || anchor.any((v) => v is! num)) return null;
    final ax = (anchor[0] as num).toDouble();
    final ay = (anchor[1] as num).toDouble();
    if (aspect < 0.05 || aspect > 20 || refW < 0.05 || refW > 1.5 || target < 0.1 || target > 2.5) return null;
    if (ax < 0 || ax > 1 || ay < 0 || ay > 1) return null;

    final profile = <({double x0, double x1})?>[];
    final rawProfile = json['profile'];
    if (rawProfile is List) {
      for (final row in rawProfile) {
        if (row is List && row.length == 2 && row[0] is num && row[1] is num) {
          final x0 = (row[0] as num).toDouble();
          final x1 = (row[1] as num).toDouble();
          profile.add(x1 > x0 ? (x0: x0, x1: x1) : null);
        } else {
          profile.add(null);
        }
      }
    }
    return FilterPlacement(
      kind: kind,
      aspect: aspect,
      anchor: Offset(ax, ay),
      refW: refW,
      target: target,
      ref: json['ref'] is String ? json['ref'] as String : 'mass',
      style: json['style'] is String ? json['style'] as String : null,
      chinY: num_('chin_y'),
      profile: profile,
      confidence: num_('kind_confidence') ?? 1,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FilterPlacement &&
      other.kind == kind &&
      other.aspect == aspect &&
      other.anchor == anchor &&
      other.refW == refW &&
      other.target == target &&
      other.ref == ref &&
      other.style == style &&
      other.chinY == chinY &&
      other.profile.length == profile.length;

  @override
  int get hashCode => Object.hash(kind, aspect, anchor, refW, target, ref, style, chinY);
}
