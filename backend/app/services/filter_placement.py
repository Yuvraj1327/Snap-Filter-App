"""Automatic placement metadata for 2D hairstyle / beard filter pictures.

Input: a picture with a transparent background (already cropped to its opaque bounds, see
`filter_imaging`). Output: what kind of filter it is and where on a face it belongs (`placement`,
schema version 2). Nobody types any of this in: it is measured from the picture's alpha mask.

How it works (and what it cannot do): see `docs/FILTER_AUTOPLACEMENT.md`. In short, this is
geometric analysis of the silhouette, not semantic understanding:

* Kind (hair / beard) is a weighted vote of silhouette features, plus the file / filter name as a
  weak hint. It reports a confidence; low confidence means "ask the admin to confirm".
* Hair anchor = the fringe line (bottom edge of the hair mass over the middle of the forehead);
  width reference = the opening between side locks when there is one, else the mass width there.
* Beard anchor = the top of the mass over the middle of the face; a coarse width profile lets the app
  follow the jaw. The beard's style (full / goatee / moustache) decides how wide it is drawn.

Everything is derived from a coarse mask (`GRID_W` columns), so one stray pixel cannot move an anchor.
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass
from typing import Literal

from PIL import Image

Kind = Literal["hair", "beard"]
PLACEMENT_VERSION = 2

GRID_W = 160  # mask columns; rows follow the picture's aspect ratio
ALPHA_ON = 40  # a mask cell is "on" when ~15% covered: keeps sparse textures (stubble) in the mask
_CENTER = (0.35, 0.65)  # the middle band of columns that decides "over the face centre"

# Face-width multiples the reference width is drawn at. Calibrated on the 15 bundled filters (whose
# hand-tuned layouts are ground truth), see `tests/test_filter_placement.py` and the status doc.
TARGET_HAIR_MASS = 1.08  # no side locks: the mass at the fringe line spans the head (median 1.081)
TARGET_HAIR_OPENING = 0.875  # side locks: the opening between them is the face (median 0.875)
TARGET_BEARD = {"full": 0.90, "goatee": 0.39, "moustache": 0.68}

# Where the app puts the anchor on a face, in face-box heights: the fringe line sits this far below
# the top of the face box; a beard's top sits this far below the nose base. Measured on the 15 bundled
# filters (median fringe 0.086, beard top 0.05 under the 0.65 nose line). Mirrored in
# `mobile/lib/features/camera/ar/placement_v2.dart`.
HAIRLINE_BELOW_BOX_TOP = 0.085
BEARD_TOP_BELOW_NOSE = 0.05
NOSE_Y_IN_BOX = 0.65  # the template face's nose base, as a fraction of the box height

_BEARD_WORDS = re.compile(r"beard|moustache|mustache|goatee|stubble|sideburn|chin|whisker|soul.?patch", re.I)
_HAIR_WORDS = re.compile(r"hair|cut|crop|quiff|pompadour|fade|bun|curl|wave|wavy|mohawk|fringe|bang|pony|braid|bob|mullet|afro|undercut|part|slick|top.?knot", re.I)


@dataclass(frozen=True)
class Mask:
    """Coarse on/off picture of the opaque pixels. `rows[y][x]` is 0 or 1."""

    width: int
    height: int
    rows: list[bytes]

    @classmethod
    def from_alpha(cls, alpha: Image.Image) -> Mask:
        w, h = alpha.size
        gw = min(GRID_W, w)
        gh = max(1, round(h * gw / w))
        small = alpha.resize((gw, gh), Image.Resampling.BOX)
        data = small.tobytes()
        rows = [bytes(1 if v >= ALPHA_ON else 0 for v in data[y * gw : (y + 1) * gw]) for y in range(gh)]
        return cls(gw, gh, rows)

    def extent(self, y: int) -> tuple[int, int] | None:
        row = self.rows[y]
        try:
            first = row.index(1)
        except ValueError:
            return None
        return first, len(row) - 1 - row[::-1].index(1)

    def band_fill(self, y: int, lo: float = _CENTER[0], hi: float = _CENTER[1]) -> float:
        a, b = int(self.width * lo), max(int(self.width * hi), int(self.width * lo) + 1)
        seg = self.rows[y][a:b]
        return sum(seg) / len(seg)

    def spans(self, y: int) -> list[tuple[int, int]]:
        out: list[tuple[int, int]] = []
        start = None
        for x, v in enumerate(self.rows[y]):
            if v and start is None:
                start = x
            elif not v and start is not None:
                out.append((start, x - 1))
                start = None
        if start is not None:
            out.append((start, self.width - 1))
        return out

    @property
    def filled(self) -> int:
        return sum(sum(r) for r in self.rows)


@dataclass(frozen=True)
class KindGuess:
    kind: Kind
    confidence: float  # 0.5 = coin toss, 1.0 = every cue agrees
    cues: dict[str, float]  # signed votes (+ beard, - hair) for the report / debugging


def _width_at(mask: Mask, y: int) -> int:
    e = mask.extent(y)
    return 0 if e is None else e[1] - e[0] + 1


def features(mask: Mask) -> dict[str, float]:
    """Silhouette measurements the classifier and the anchor finders use."""
    h, w = mask.height, mask.width
    total = mask.filled or 1
    cy = sum(y * sum(r) for y, r in enumerate(mask.rows)) / total / h
    top = max(1, round(h * 0.2))
    widths_top = sum(_width_at(mask, y) for y in range(top)) / top
    widths_bot = sum(_width_at(mask, y) for y in range(h - top, h)) / top
    center_fill = [mask.band_fill(y) for y in range(h)]
    bottom_center = sum(center_fill[h - top :]) / top
    top_center = sum(center_fill[:top]) / top
    return {
        "aspect": h / w,
        "fill": total / (w * h),
        "cy": cy,  # vertical centre of mass, 0 top .. 1 bottom
        "taper": widths_bot / max(widths_top, 1e-6),  # <1: narrower at the bottom (chin), >=1: hair
        "top_center": top_center,
        "bottom_center": bottom_center,
    }


def guess_kind(mask: Mask, name_hint: str | None = None) -> KindGuess:
    """Hair or beard? Positive votes mean beard.

    Hair sits ON TOP of a face: its mass is wide and shallow, with side locks / a flat fringe edge at
    the bottom, so it does not narrow downwards. A beard hangs UNDER the nose and ends in a chin: it
    narrows towards the bottom, or is a small wide moustache or a narrow tall goatee.
    """
    f = features(mask)
    cues: dict[str, float] = {}

    # Does the mass reach the bottom edge over the middle? A chin / goatee does. Hair frames the face,
    # so its middle is open at the bottom (the forehead and face show through).
    bc = f["bottom_center"]
    cues["chin"] = 1.5 if bc >= 0.6 else (-1.2 if bc <= 0.15 else (bc - 0.375) / 0.225 * 1.3)
    # Narrowing towards the bottom hints at a beard (hair stays as wide or widens downwards).
    cues["taper"] = max(-1.0, min(1.0, (0.85 - f["taper"]) * 2)) * 0.6
    # A hanging shape has its mass low; hair sits on the head.
    cues["mass_low"] = max(-1.0, min(1.0, (f["cy"] - 0.5) * 6)) * 0.5
    # A flat wide strip is a moustache; nothing else in the catalogue is that flat.
    cues["flat"] = 3.0 if f["aspect"] < 0.42 else 0.0
    score = sum(cues.values())

    if name_hint:
        beard_hit = bool(_BEARD_WORDS.search(name_hint))
        hair_hit = bool(_HAIR_WORDS.search(name_hint))
        if beard_hit and not hair_hit:
            cues["name_hint"] = 0.8
            score += 0.8
        elif hair_hit and not beard_hit:
            cues["name_hint"] = -0.8
            score -= 0.8

    kind: Kind = "beard" if score > 0 else "hair"
    confidence = 0.5 + min(abs(score) / 4.0, 0.5)
    return KindGuess(kind, round(confidence, 3), {k: round(v, 3) for k, v in cues.items()})


# ---------------------------------------------------------------- anchors


def _top_run_end(mask: Mask, min_fill: float = 0.4) -> int:
    """Last row of the first solid run in the centre band (small gaps are bridged)."""
    h = mask.height
    gap_ok = max(1, round(h * 0.02))
    first = next((y for y in range(h) if mask.band_fill(y) >= min_fill), None)
    if first is None:
        return h - 1
    last = first
    gap = 0
    for y in range(first, h):
        if mask.band_fill(y) >= min_fill:
            last, gap = y, 0
        else:
            gap += 1
            if gap > gap_ok:
                break
    return last


def _opening(mask: Mask, fringe: int) -> tuple[float, float] | None:
    """Gap between left and right locks just below the fringe line, as (centre, width) fractions."""
    h, w = mask.height, mask.width
    measured: list[tuple[int, int]] = []
    rows = range(fringe + max(1, round(h * 0.06)), min(h, fringe + max(3, round(h * 0.30))))
    mid = w // 2
    for y in rows:
        spans = mask.spans(y)
        left = [s for s in spans if s[1] < mid]
        right = [s for s in spans if s[0] > mid]
        centre_hit = any(s[0] <= mid <= s[1] for s in spans)
        if left and right and not centre_hit:
            measured.append((left[-1][1] + 1, right[0][0] - 1))
    if len(measured) < 3:
        return None
    gaps = sorted(measured, key=lambda g: g[1] - g[0])
    lo, hi = gaps[len(gaps) // 2]  # the median gap: robust to wisps
    if (hi - lo + 1) < w * 0.18:
        return None
    return (lo + hi) / 2 / w, (hi - lo + 1) / w


def hair_placement(mask: Mask) -> dict:
    h, w = mask.height, mask.width
    fringe = _top_run_end(mask)
    rows = range(max(0, fringe - max(1, round(h * 0.05))), fringe + 1)
    mids = [(e[0] + e[1]) / 2 for e in (mask.extent(y) for y in rows) if e]
    cx = (sum(mids) / len(mids) + 0.5) / w if mids else 0.5
    opening = _opening(mask, fringe)
    if opening:
        ocx, ow = opening
        return {
            "anchor": [round(ocx, 4), round((fringe + 1) / h, 4)],
            "ref_w": round(ow, 4),
            "ref": "opening",
            "target": TARGET_HAIR_OPENING,
        }
    widths = [_width_at(mask, y) for y in rows]
    ref_w = (sum(widths) / len(widths)) / w
    return {
        "anchor": [round(cx, 4), round((fringe + 1) / h, 4)],
        "ref_w": round(ref_w, 4),
        "ref": "mass",
        "target": TARGET_HAIR_MASS,
    }


def beard_style(mask: Mask) -> str:
    f = features(mask)
    if f["aspect"] < 0.42:
        return "moustache"
    if f["aspect"] > 1.0:
        return "goatee"
    return "full"


def beard_placement(mask: Mask) -> dict:
    h, w = mask.height, mask.width
    style = beard_style(mask)
    centre_rows = [y for y in range(h) if mask.band_fill(y) >= 0.3]
    top = centre_rows[0] if centre_rows else 0
    chin = centre_rows[-1] if centre_rows else h - 1
    # Horizontal centre: middle of the mass over the upper part of the beard.
    sample = [y for y in range(top, min(h, top + max(2, round(h * 0.25))))]
    mids = [(e[0] + e[1]) / 2 for e in (mask.extent(y) for y in sample) if e]
    cx = (sum(mids) / len(mids) + 0.5) / w if mids else 0.5
    max_w = max(_width_at(mask, y) for y in range(h)) / w
    # Half-width profile at 8 evenly spaced rows: lets the app follow the jaw line.
    profile = []
    for i in range(8):
        y = min(h - 1, int((i + 0.5) * h / 8))
        e = mask.extent(y)
        profile.append([round((e[0] + 0.0) / w, 3), round((e[1] + 1.0) / w, 3)] if e else None)
    return {
        "anchor": [round(cx, 4), round(top / h, 4)],
        "ref_w": round(max_w, 4),
        "ref": "cheek",
        "target": TARGET_BEARD[style],
        "style": style,
        "chin_y": round((chin + 1) / h, 4),
        "profile": profile,
    }


def analyze_mask(mask: Mask, aspect: float, *, name_hint: str | None = None, kind: Kind | None = None) -> dict:
    """Placement metadata (schema v2). `kind` forces the kind (an admin's correction)."""
    guess = guess_kind(mask, name_hint)
    chosen: Kind = kind or guess.kind
    body = hair_placement(mask) if chosen == "hair" else beard_placement(mask)
    return {
        "v": PLACEMENT_VERSION,
        "kind": chosen,
        "aspect": round(aspect, 4),
        "kind_confidence": 1.0 if kind else guess.confidence,
        **body,
    }


# ---------------------------------------------------------------- validation
_REFS = ("opening", "mass", "cheek")
_STYLES = ("full", "goatee", "moustache")


def _num(value: object) -> float | None:
    """A finite real number (bools and NaN/inf are not numbers here), or None."""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value) if math.isfinite(value) else None


def validate_placement(p: object) -> list[str]:
    """Why a placement record is unusable; an empty list means it is fine.

    The ranges are the ones the app's `FilterPlacement.tryParse` enforces, so a record that passes here
    is one the camera will actually use instead of silently falling back to the built-in layout.
    """
    if not isinstance(p, dict):
        return ["Placement is missing."]
    errors: list[str] = []
    if p.get("v") != PLACEMENT_VERSION or isinstance(p.get("v"), bool):
        errors.append(f"Placement version must be {PLACEMENT_VERSION}.")
    kind = p.get("kind")
    if kind not in ("hair", "beard"):
        errors.append("Placement type must be 'hair' or 'beard'.")

    def check(key: str, lo: float, hi: float) -> float | None:
        value = _num(p.get(key))
        if value is None or not lo <= value <= hi:
            errors.append(f"'{key}' must be a number between {lo} and {hi}.")
            return None
        return value

    check("aspect", 0.05, 20)
    check("ref_w", 0.05, 1.5)
    check("target", 0.1, 2.5)
    check("kind_confidence", 0, 1)
    anchor = p.get("anchor")
    if not (isinstance(anchor, list) and len(anchor) == 2 and all((v := _num(a)) is not None and 0 <= v <= 1 for a in anchor)):
        errors.append("'anchor' must be two numbers between 0 and 1.")
    if p.get("ref") not in _REFS:
        errors.append(f"'ref' must be one of {', '.join(_REFS)}.")

    if kind == "beard":
        if p.get("style") not in _STYLES:
            errors.append(f"Beard 'style' must be one of {', '.join(_STYLES)}.")
        check("chin_y", 0, 1)
        profile = p.get("profile")
        if not (isinstance(profile, list) and len(profile) == 8):
            errors.append("Beard 'profile' must have 8 rows.")
        else:
            for row in profile:
                if row is None:
                    continue
                x = [_num(v) for v in row] if isinstance(row, list) and len(row) == 2 else [None]
                if None in x or not 0 <= x[0] < x[1] <= 1:  # type: ignore[operator]
                    errors.append("Each beard 'profile' row must be null or [x0, x1] with 0 <= x0 < x1 <= 1.")
                    break
    return errors
