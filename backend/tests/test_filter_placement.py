"""Automatic filter analysis, validated against the 15 bundled filters.

The bundled filters are the only pictures with known ground truth: they were drawn on a template face
whose geometry is in `mobile/tool/filter_art/art_kit.dart`. These tests therefore measure how close the
automatic metadata comes to the hand-tuned layouts, and they pin the behaviour so a later change to the
analyzer cannot silently make it worse. They do NOT prove the analyzer works on arbitrary pictures:
all 15 come from one art style and the analyzer's constants were calibrated on them.
"""

import io
import json
import statistics
from pathlib import Path

import pytest
from PIL import Image

from app.services import filter_imaging as imaging
from app.services.filter_placement import Mask, analyze_mask, guess_kind

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "mobile" / "assets" / "filters"
FIXTURE = ROOT / "mobile" / "test" / "fixtures" / "filter_placements.json"

# Template geometry of the bundled art (face units; the picture is exported at `scale` px per unit).
HAIR = {  # slug: (canvas height in units, edge fraction)
    "classic_short": (1000, 0.32), "textured_crop": (1000, 0.32), "side_part": (1000, 0.32),
    "modern_quiff": (1000, 0.32), "pompadour": (1100, 0.32), "undercut": (1000, 0.32),
    "slick_back": (1000, 0.32), "curly_top": (1000, 0.32), "wavy_medium": (1300, 0.62),
    "long_layered": (1750, 1.12),
}
BEARDS = ["full_beard", "goatee", "light_stubble", "mustache", "short_boxed_beard"]
STYLE = {"full_beard": "full", "short_boxed_beard": "full", "light_stubble": "full", "goatee": "goatee", "mustache": "moustache"}


def _png(path: Path) -> bytes:
    buf = io.BytesIO()
    Image.open(path).convert("RGBA").save(buf, "PNG")
    return buf.getvalue()


def _all():
    for slug in HAIR:
        yield slug, "hair", ASSETS / "hairstyles" / f"{slug}.webp"
    for slug in BEARDS:
        yield slug, "beard", ASSETS / "beards" / f"{slug}.webp"


@pytest.fixture(scope="module")
def processed():
    return {slug: (kind, imaging.process_filter_image(_png(path))) for slug, kind, path in _all()}


# ---------------------------------------------------------------- kind detection
def test_kind_is_detected_for_all_bundled_filters_without_name_hints(processed):
    wrong = {s: r.kind for s, (truth, r) in processed.items() if r.kind != truth}
    assert wrong == {}


def test_kind_detection_does_not_depend_on_the_name(processed):
    for slug, truth, path in _all():
        im = Image.open(path).convert("RGBA")
        trimmed = im.crop(im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox())
        mask = Mask.from_alpha(trimmed.getchannel("A"))
        assert guess_kind(mask).kind == truth, slug


def test_uncertain_detections_are_flagged_for_review_not_hidden(processed):
    flagged = {s for s, (_, r) in processed.items() if r.needs_review}
    assert flagged <= {"mustache"}  # the flat strip is the one shape the cues are least sure about
    for slug, (_, r) in processed.items():
        if r.needs_review:
            assert any("Not sure" in w for w in r.warnings), slug


def test_admin_override_wins_and_is_fully_confident():
    _, _, path = next(iter(_all()))
    r = imaging.process_filter_image(_png(path), kind="beard")
    assert r.kind == "beard" and r.placement["kind"] == "beard" and r.kind_confidence == 1.0
    assert r.alternative_placement["kind"] == "hair"


def test_name_hint_only_breaks_ties_it_does_not_override_geometry():
    path = ASSETS / "hairstyles" / "classic_short.webp"
    assert imaging.process_filter_image(_png(path), name_hint="beard.png").kind == "hair"


# ---------------------------------------------------------------- anchors vs. the template ground truth
def test_hair_anchor_and_width_match_the_hand_tuned_layouts(processed):
    scale = 0.6
    fringe, implied = [], []
    for slug, (height, edge) in HAIR.items():
        r = processed[slug][1]
        p = r.placement
        im = Image.open(ASSETS / "hairstyles" / f"{slug}.webp").convert("RGBA")
        box = im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox()
        origin_y = (height - edge * 1300) * scale
        ay = (box[1] + p["anchor"][1] * (box[3] - box[1]) - origin_y) / scale / 1300  # face-box heights
        ax = (box[0] + p["anchor"][0] * (box[2] - box[0]) - 750 * scale) / scale / 1000
        fringe.append(ay)
        implied.append(p["ref_w"] * (box[2] - box[0]) / scale / 1000)
        assert abs(ax) < 0.07, f"{slug}: anchor off the face centre by {ax:.3f}"
        assert -0.02 < ay < 0.22, f"{slug}: fringe line at {ay:.3f} of the face height"
        assert p["ref"] == "opening"
        # Worst case on this set is slick_back (opening measured 0.715 vs the 0.875 median).
        assert abs(implied[-1] - p["target"]) < 0.18, f"{slug}: width {implied[-1]:.3f} vs target {p['target']}"
    assert abs(statistics.median(fringe) - 0.085) < 0.02  # the constant the app uses
    assert abs(statistics.median(implied) - 0.875) < 0.03


def test_beard_anchor_style_and_width_match_the_hand_tuned_layouts(processed):
    scale = 0.5
    for slug in BEARDS:
        p = processed[slug][1].placement
        im = Image.open(ASSETS / "beards" / f"{slug}.webp").convert("RGBA")
        box = im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox()
        origin_y = -(0.65 * 1300 + 0.03 * 1300) * scale
        top = (box[1] + p["anchor"][1] * (box[3] - box[1]) - origin_y) / scale / 1300
        width = p["ref_w"] * (box[2] - box[0]) / scale / 1000
        assert p["style"] == STYLE[slug], slug
        assert abs(top - 0.70) < 0.05, f"{slug}: top at {top:.3f} (nose line 0.65 + 0.05)"
        assert abs(width - p["target"]) < 0.16, f"{slug}: width {width:.3f} vs target {p['target']}"


def test_template_layout_reproduces_the_hand_tuned_picture_position(processed):
    """The frontal layout the preview/app computes, compared with where the art was drawn (face units)."""
    errors = []
    for slug, height_edge in HAIR.items():
        height, edge = height_edge
        r = processed[slug][1]
        left, top, w, h = imaging.layout_on_template(r.placement)
        im = Image.open(ASSETS / "hairstyles" / f"{slug}.webp").convert("RGBA")
        box = im.getchannel("A").point(lambda a: 255 if a > 8 else 0).getbbox()
        scale = 0.6
        truth_left = (box[0] - 750 * scale) / scale
        truth_top = (box[1] - (height - edge * 1300) * scale) / scale
        truth_w = (box[2] - box[0]) / scale
        errors.append((abs(left - truth_left) / 1000, abs(top - truth_top) / 1300, abs(w - truth_w) / truth_w))
    # Typical case: within a few percent. Worst cases (side_part, slick_back: their opening between the
    # sideburns is measured narrower/wider than the art's own scale) are bounded, not hidden.
    for column, typical, worst in ((0, 0.03, 0.14), (1, 0.04, 0.08), (2, 0.04, 0.25)):
        values = [e[column] for e in errors]
        assert statistics.median(values) < typical, values
        assert max(values) < worst, values


# ---------------------------------------------------------------- synthetic shapes
def _blob(w, h, boxes) -> Image.Image:
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for box in boxes:
        im.paste((90, 60, 40, 255), box)
    return im


def test_hair_without_side_locks_falls_back_to_the_mass_width():
    # A solid cap, no gap between locks below the fringe.
    cap = _blob(400, 200, [(0, 0, 400, 120)])
    p = analyze_mask(Mask.from_alpha(cap.getchannel("A")), 0.5, kind="hair")
    assert p["ref"] == "mass" and p["anchor"][1] == pytest.approx(0.6, abs=0.05)
    assert p["ref_w"] == pytest.approx(1.0, abs=0.02)


def test_anchor_is_independent_of_transparent_padding():
    inner = _blob(300, 200, [(0, 0, 300, 100), (0, 100, 40, 200), (260, 100, 300, 200)])
    padded = Image.new("RGBA", (500, 400), (0, 0, 0, 0))
    padded.alpha_composite(inner, (100, 90))
    a = imaging.process_filter_image(_png_of(inner)).placement
    b = imaging.process_filter_image(_png_of(padded)).placement
    assert a["anchor"] == b["anchor"] and a["ref_w"] == b["ref_w"] and a["aspect"] == b["aspect"]


def _png_of(im: Image.Image) -> bytes:
    buf = io.BytesIO()
    im.save(buf, "PNG")
    return buf.getvalue()


# ---------------------------------------------------------------- processing / optimisation
def test_outputs_are_optimised_transparent_webp(processed):
    for slug, (_, r) in processed.items():
        asset = Image.open(io.BytesIO(r.asset_webp))
        assert asset.format == "WEBP" and asset.mode == "RGBA", slug
        assert max(asset.size) <= imaging.MAX_ASSET_SIDE
        assert asset.getchannel("A").getbbox() == (0, 0, *asset.size), f"{slug}: padding was not trimmed"
        assert asset.size == r.asset_size
        thumb = Image.open(io.BytesIO(r.thumbnail_webp))
        preview = Image.open(io.BytesIO(r.preview_webp))
        assert thumb.size == (imaging.THUMB_SIDE, imaging.THUMB_SIDE)
        assert preview.width == imaging.PREVIEW_WIDTH
        assert len(r.asset_webp) < 120_000 and len(r.thumbnail_webp) < 30_000
        assert r.placement["aspect"] == pytest.approx(asset.height / asset.width, abs=1e-3)


def test_large_pictures_are_downscaled_and_padding_removed():
    big = Image.new("RGBA", (3000, 2000), (0, 0, 0, 0))
    big.paste((200, 30, 30, 255), (500, 400, 2500, 1100))
    r = imaging.process_filter_image(_png_of(big), name_hint="beard")
    assert max(r.asset_size) == imaging.MAX_ASSET_SIDE
    assert r.source_size == (3000, 2000)
    assert r.asset_size[0] / r.asset_size[1] == pytest.approx(2000 / 700, rel=0.02)


def test_resizing_leaves_no_dark_halo_at_soft_edges():
    soft = Image.new("RGBA", (1600, 800), (0, 0, 0, 0))
    for x in range(1600):  # white block with a 100px alpha ramp on the right edge
        a = 255 if x < 1400 else max(0, 255 - (x - 1400) * 255 // 200)
        soft.paste((255, 255, 255, a), (x, 0, x + 1, 800))
    out = Image.open(io.BytesIO(imaging.process_filter_image(_png_of(soft), kind="hair").asset_webp))
    px = [out.getpixel((x, 100)) for x in range(out.width - 60, out.width)]
    visible = [p for p in px if p[3] > 60]
    assert visible and min(min(p[:3]) for p in visible) > 200  # still white, not greyed by the alpha ramp


# ---------------------------------------------------------------- rejections
@pytest.mark.parametrize(
    ("make", "code"),
    [
        (lambda: b"", "empty_file"),
        (lambda: b"not an image at all", "not_an_image"),
        (lambda: _jpeg(), "unsupported_format"),
        (lambda: _opaque_png(), "no_transparency"),
        (lambda: _png_of(Image.new("RGBA", (300, 300), (0, 0, 0, 0))), "empty_picture"),
        (lambda: _png_of(Image.new("RGBA", (20, 20), (1, 2, 3, 255))), "image_too_small"),
        (lambda: _png_of(_blob(400, 400, [(100, 100, 108, 108)])), "picture_too_sparse"),
        (lambda: _png_of(Image.new("RGBA", (6000, 6000), (0, 0, 0, 0))), "image_too_large"),
        (lambda: _truncated_png(), "corrupt_image"),
        (lambda: _animated_webp(), "animated_image"),
    ],
)
def test_unusable_uploads_are_rejected_with_a_clear_code(make, code):
    with pytest.raises(imaging.ImageRejected) as exc:
        imaging.process_filter_image(make())
    assert exc.value.code == code
    assert exc.value.message


def test_oversized_upload_is_rejected_before_decoding():
    with pytest.raises(imaging.ImageRejected) as exc:
        imaging.process_filter_image(b"\x00" * (imaging.MAX_UPLOAD_BYTES + 1))
    assert exc.value.code == "file_too_large"


def _jpeg() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (200, 200), (10, 20, 30)).save(buf, "JPEG")
    return buf.getvalue()


def _opaque_png() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (200, 200), (10, 20, 30)).save(buf, "PNG")
    return buf.getvalue()


def _truncated_png() -> bytes:
    data = _png_of(_blob(300, 300, [(10, 10, 290, 290)]))
    return data[: len(data) // 2]


def _animated_webp() -> bytes:
    frames = [_blob(100, 100, [(10, 10, 90, 90)]), _blob(100, 100, [(20, 20, 80, 80)])]
    buf = io.BytesIO()
    frames[0].save(buf, "WEBP", save_all=True, append_images=frames[1:], duration=100)
    return buf.getvalue()


# ---------------------------------------------------------------- the app fixture stays in sync
def test_app_fixture_matches_the_analyzer(processed):
    """`mobile/test/fixtures/filter_placements.json` is what the Flutter placement tests are checked
    against. Regenerate it with `python scripts/export_placement_fixture.py` after changing the analyzer."""
    expected = {
        slug: {"placement": r.placement, "template_rect": [round(v, 2) for v in imaging.layout_on_template(r.placement)]}
        for slug, (_, r) in processed.items()
    }
    assert FIXTURE.exists(), "run backend/scripts/export_placement_fixture.py"
    assert json.loads(FIXTURE.read_text()) == json.loads(json.dumps(expected))


# ------------------------------------------------------------------ validate_placement
def _good_beard():
    from app.services.filter_placement import PLACEMENT_VERSION

    return {
        "v": PLACEMENT_VERSION, "kind": "beard", "aspect": 1.2, "kind_confidence": 0.9, "anchor": [0.5, 0.1],
        "ref_w": 0.9, "ref": "cheek", "target": 0.9, "style": "full", "chin_y": 0.95,
        "profile": [[0.1, 0.9]] * 7 + [None],
    }


def test_validate_accepts_a_good_beard_record():
    from app.services.filter_placement import validate_placement

    assert validate_placement(_good_beard()) == []


@pytest.mark.parametrize(
    "change",
    [
        {"v": 3}, {"v": True}, {"kind": "hat"}, {"aspect": 0.01}, {"aspect": float("nan")}, {"aspect": True},
        {"ref_w": 2}, {"target": 0}, {"kind_confidence": 1.5}, {"anchor": [0.5]}, {"anchor": [0.5, -0.1]},
        {"anchor": "mid"}, {"ref": "ear"}, {"style": "mullet"}, {"chin_y": 3}, {"profile": [None] * 7},
        {"profile": [[0.9, 0.1]] * 8}, {"profile": [[0.1]] * 8}, {"profile": "x"},
    ],
)
def test_validate_rejects_each_kind_of_bad_value(change):
    from app.services.filter_placement import validate_placement

    assert validate_placement({**_good_beard(), **change})


@pytest.mark.parametrize("value", [None, [], "x", 3])
def test_validate_rejects_non_objects(value):
    from app.services.filter_placement import validate_placement

    assert validate_placement(value) == ["Placement is missing."]


def test_every_generated_placement_for_the_bundled_pictures_validates(processed):
    from app.services.filter_placement import validate_placement

    assert processed  # the 15 bundled pictures
    for slug, (_, result) in processed.items():
        assert validate_placement(result.placement) == [], slug
        assert validate_placement(result.alternative_placement) == [], slug


def test_validation_agrees_with_the_apps_parser_on_the_shared_cases():
    """The same cases are checked by `FilterPlacement.tryParse` in mobile/test/camera/placement_v2_test.dart."""
    from app.services.filter_placement import validate_placement

    cases = json.loads((ROOT / "mobile" / "test" / "fixtures" / "placement_validation_cases.json").read_text())
    assert len(cases) >= 15
    for case in cases:
        assert (validate_placement(case["placement"]) == []) is case["valid"], case["name"]
