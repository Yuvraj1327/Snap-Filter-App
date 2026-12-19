import 'dart:math' as math;
import 'dart:ui';

import '../domain/ar_models.dart';
import '../domain/face_models.dart';

/// Where on the face a 2D overlay image sits.
enum OverlayAnchor {
  /// On the head: the picture's bottom edge rests on the forehead (hair, caps, crowns).
  hair,

  /// On the lower face: the picture starts under the nose (beards, moustaches).
  beard,

  /// Across the eyes (glasses, masks over the eyes).
  glasses,
}

/// Which anchor a filter uses. Filters carry no placement data yet, so it follows the words in the
/// category and filter names; anything else is treated as hair.
OverlayAnchor overlayAnchorFor({String? categoryName, String? name}) {
  final text = '${categoryName ?? ''} ${name ?? ''}'.toLowerCase();
  if (RegExp(r'beard|moustache|mustache|goatee|stubble|sideburn').hasMatch(text)) {
    return OverlayAnchor.beard;
  }
  if (RegExp(r'glass|shade|spectacle|goggle|eyewear').hasMatch(text)) {
    return OverlayAnchor.glasses;
  }
  return OverlayAnchor.hair;
}

/// Where and how large to draw the overlay, in the camera image's own coordinates (the same space
/// as [TrackedFace]). The centre is the picture's centre; [angle] is the clockwise turn in radians.
class OverlayPlacement {
  const OverlayPlacement({
    required this.center,
    required this.width,
    required this.height,
    required this.angle,
  });

  final Offset center;
  final double width;
  final double height;
  final double angle;

  static OverlayPlacement lerp(OverlayPlacement a, OverlayPlacement b, double t) => OverlayPlacement(
        center: Offset.lerp(a.center, b.center, t)!,
        width: lerpDouble(a.width, b.width, t)!,
        height: lerpDouble(a.height, b.height, t)!,
        angle: lerpDouble(a.angle, b.angle, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is OverlayPlacement &&
      other.center == center &&
      other.width == width &&
      other.height == height &&
      other.angle == angle;

  @override
  int get hashCode => Object.hash(center, width, height, angle);
}

/// The face the overlay follows: the biggest one in the frame (one filter, one face).
TrackedFace? primaryFace(FaceFrame frame) {
  TrackedFace? best;
  for (final face in frame.faces) {
    if (best == null || face.boundingBox.width * face.boundingBox.height > best.boundingBox.width * best.boundingBox.height) {
      best = face;
    }
  }
  return best;
}

/// Head tilt in radians (clockwise positive, as drawn on screen). Taken from the line between the
/// eyes, which does not depend on how a tracker signs its roll angle; the tracker's roll is only the
/// fallback when the eyes are not found.
double faceAngle(TrackedFace face) {
  final l = face.points[FacePoint.leftEye];
  final r = face.points[FacePoint.rightEye];
  if (l != null && r != null && (l - r).distance > 1) {
    final a = l.dx <= r.dx ? l : r;
    final b = l.dx <= r.dx ? r : l;
    return math.atan2(b.dy - a.dy, b.dx - a.dx);
  }
  final roll = face.headRoll;
  // A positive tracker roll is a counter-clockwise tilt, i.e. negative on screen.
  return roll == null ? 0 : -roll * math.pi / 180;
}

Offset _mid(Offset a, Offset b) => Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);

Offset _rotate(Offset v, double angle) {
  final c = math.cos(angle);
  final s = math.sin(angle);
  return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
}

/// Placement of an overlay picture whose height/width ratio is [aspect], for [face].
/// [fit] overrides the default layout for pictures drawn on a different template.
OverlayPlacement placeOverlay(TrackedFace face, OverlayAnchor anchor, double aspect, {OverlayFit? fit}) {
  final box = face.boundingBox;
  final faceW = box.width;
  final faceH = box.height;
  final angle = faceAngle(face);
  final pivot = box.center;
  final leftEye = face.points[FacePoint.leftEye];
  final rightEye = face.points[FacePoint.rightEye];
  final hasEyes = leftEye != null && rightEye != null;

  double width;
  Offset center; // before the head tilt is applied
  switch (anchor) {
    case OverlayAnchor.hair:
      width = faceW * (fit?.widthScale ?? 1.5);
      final bottom = box.top + faceH * (fit?.edge ?? 0.32);
      center = Offset(box.center.dx, bottom - width * aspect / 2);
    case OverlayAnchor.beard:
      width = faceW * (fit?.widthScale ?? 1.1);
      final nose = face.points[FacePoint.noseBase];
      final left = face.points[FacePoint.leftMouth];
      final right = face.points[FacePoint.rightMouth];
      final gap = fit?.edge ?? 0.03;
      final top = nose != null ? nose.dy + faceH * gap : box.top + faceH * (0.55 + gap);
      final x = (left != null && right != null) ? _mid(left, right).dx : box.center.dx;
      center = Offset(x, top + width * aspect / 2);
    case OverlayAnchor.glasses:
      if (hasEyes) {
        width = (leftEye - rightEye).distance * 2.2;
        center = _mid(leftEye, rightEye);
      } else {
        width = faceW * 0.95;
        center = Offset(box.center.dx, box.top + faceH * 0.38);
      }
  }
  // Tilt the whole placement about the middle of the face, like the head itself.
  final tilted = pivot + _rotate(center - pivot, angle);
  return OverlayPlacement(center: tilted, width: width, height: width * aspect, angle: angle);
}
