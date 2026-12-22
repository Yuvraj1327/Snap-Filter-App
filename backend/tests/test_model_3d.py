"""GLB validation and automatic fitting metadata (no database)."""

import json
import struct
from pathlib import Path

import pytest

from app.services.model_3d import MAX_BYTES, TEMPLATE, GlbError, analyze_glb, parse_glb
from tests.glb_helpers import cap_on_skull, chin_beard, make_glb, png_bytes

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "lens_studio" / "catalog" / "catalog.json"
needs_catalog = pytest.mark.skipif(not CATALOG.exists(), reason="the generated catalogue is not in this checkout")


# ---------------------------------------------------------------- valid models
def test_hair_like_shell_is_detected_and_fitted_with_no_manual_values():
    a = analyze_glb(make_glb(cap_on_skull()))
    assert a.status == "ok" and a.kind == "hair" and a.problems == []
    assert a.fit["offsetCm"] == TEMPLATE["hair"]["offsetCm"] and a.fit["modelScale"] == 1.0
    assert a.fit["occluders"] and a.fit["adaptChin"] is False and "jawMorph" not in a.fit
    assert a.stats["penetrationRatio"] == 0.0 and a.stats["contactRatio"] > 0.9


def test_beard_like_shell_gets_chin_fit():
    a = analyze_glb(make_glb(chin_beard()))
    assert a.status == "ok" and a.kind == "beard"
    assert (
        a.fit["adaptChin"] is True
        and a.fit["chinModelYCm"] == -11.8
        and a.fit["offsetCm"] == TEMPLATE["beard"]["offsetCm"]
    )


def test_a_jaw_open_morph_target_is_picked_up():
    def patch(doc):
        doc["meshes"][0]["extras"] = {"targetNames": ["jawOpen"]}

    a = analyze_glb(make_glb(chin_beard(), doc_patch=patch))
    assert a.fit["jawMorph"] == "jawOpen" and a.fit["jawGain"] == 1.2


def test_texture_dimensions_are_measured():
    a = analyze_glb(make_glb(cap_on_skull(), texture=png_bytes(64, 32)))
    assert a.stats["textures"] == 1 and a.stats["textureMaxPx"] == 64


def test_model_scale_normalises_a_model_authored_slightly_larger_than_the_template():
    big = [(x * 1.04, y * 1.04, z * 1.04) for x, y, z in cap_on_skull()]
    a = analyze_glb(make_glb(big))
    assert a.status == "ok" and 0.95 < a.fit["modelScale"] < 0.98  # about 1 / 1.04


def test_a_narrow_style_is_not_inflated_to_the_head_width():
    # A goatee-like partial beard only touches the chin: its contact width says nothing about its size, so it must keep scale 1.
    a = analyze_glb(make_glb(chin_beard()))
    assert a.fit["modelScale"] == 1.0


def test_a_model_far_off_the_template_is_reviewed_not_silently_rescaled():
    huge = [(x * 1.4, y * 1.4, z * 1.4) for x, y, z in cap_on_skull()]
    a = analyze_glb(make_glb(huge))
    assert a.status == "needs_review"


def test_forced_kind_is_reported_when_the_shape_disagrees():
    a = analyze_glb(make_glb(chin_beard()), force_kind="hair")
    assert (
        a.kind == "hair" and a.stats["detectedKind"] == "beard" and any("looks like a beard" in w for w in a.warnings)
    )


# ---------------------------------------------------------------- review, not silent acceptance
def test_a_model_that_sinks_into_the_head_needs_review():
    inside = [(x * 0.9, y * 0.9, z * 0.9) for x, y, z in cap_on_skull()]
    a = analyze_glb(make_glb(inside))
    assert a.status == "needs_review" and any("sink into" in w for w in a.warnings)


def test_a_floating_model_needs_review():
    floating = [(x, y + 0.25, z) for x, y, z in cap_on_skull()]
    a = analyze_glb(make_glb(floating))
    assert a.status == "needs_review" and any("floating" in w for w in a.warnings)


def test_an_ambiguous_shape_asks_a_person_to_confirm_the_type():
    a = analyze_glb(make_glb([(0.0, y, 0.09) for y in (-0.01, 0.0, 0.02)]))
    assert a.kind is None and a.status == "needs_review" and a.fit is None


# ---------------------------------------------------------------- invalid files
@pytest.mark.parametrize(
    "blob, fragment",
    [
        (b"not a glb at all, just text........", "wrong magic"),
        (b"glTF", "too small"),
        (make_glb(cap_on_skull(), version=1), "Unsupported glTF version"),
        (make_glb(cap_on_skull(), truncate=7), "does not match the file size"),
    ],
)
def test_corrupt_files_are_rejected_with_a_readable_reason(blob, fragment):
    a = analyze_glb(blob)
    assert a.status == "invalid" and fragment in " ".join(a.problems)


def test_oversized_file_is_rejected_before_parsing():
    a = analyze_glb(b"\0" * 100, max_bytes=50)
    assert a.status == "invalid" and "limit" in a.problems[0]
    assert MAX_BYTES == 8 * 1024 * 1024


def test_required_compression_extensions_are_refused():
    def patch(doc):
        doc["extensionsRequired"] = ["KHR_draco_mesh_compression"]

    assert "unsupported extension" in " ".join(analyze_glb(make_glb(cap_on_skull(), doc_patch=patch)).problems)


def test_external_files_are_refused():
    def patch(doc):
        doc["images"] = [{"uri": "https://example.com/hair.png"}]

    assert "External files" in " ".join(analyze_glb(make_glb(cap_on_skull(), doc_patch=patch)).problems)


def test_nan_positions_and_bad_indices_are_refused():
    assert "NaN" in " ".join(analyze_glb(make_glb([(float("nan"), 0, 0), (0, 1, 0), (1, 0, 0)])).problems)
    assert "index" in " ".join(analyze_glb(make_glb([(0, 0, 0), (0, 1, 0), (1, 0, 0)], indices=[0, 1, 9])).problems)


def test_a_non_triangle_primitive_is_refused():
    def patch(doc):
        doc["meshes"][0]["primitives"][0]["mode"] = 1

    assert "triangle" in " ".join(analyze_glb(make_glb(cap_on_skull(), doc_patch=patch)).problems)


def test_oversized_textures_are_flagged():
    a = analyze_glb(make_glb(cap_on_skull(), texture=png_bytes(4096, 16)))
    assert a.status == "invalid" and "limit" in " ".join(a.problems)


def test_a_model_with_no_mesh_is_refused():
    def patch(doc):
        doc["meshes"] = []
        doc["nodes"] = [{}]

    assert "no mesh" in " ".join(analyze_glb(make_glb(cap_on_skull(), doc_patch=patch)).problems)


def test_random_garbage_never_raises():
    import random

    rng = random.Random(7)
    good = make_glb(cap_on_skull())
    for _ in range(60):
        blob = bytearray(good)
        for _ in range(rng.randint(1, 12)):
            blob[rng.randrange(len(blob))] = rng.randrange(256)
        a = analyze_glb(bytes(blob))  # must return an analysis, never an exception
        assert a.status in ("ok", "needs_review", "invalid")


def test_parse_glb_rejects_a_json_chunk_that_is_not_first():
    good = make_glb(cap_on_skull())
    bad = good[:16] + struct.pack("<I", 0x004E4942) + good[20:]
    with pytest.raises(GlbError):
        parse_glb(bad)


# ---------------------------------------------------------------- the 150-filter catalogue
@needs_catalog
def test_all_150_catalogue_models_validate_and_have_the_expected_split():
    m = json.loads(CATALOG.read_text())
    items = m["items"]
    assert len(items) == 150 == len({i["id"] for i in items})
    assert sum(i["kind"] == "hair" for i in items) == 100 and sum(i["kind"] == "beard" for i in items) == 50
    bad = []
    for i in items:
        blob = (ROOT / i["model"]).read_bytes()
        a = analyze_glb(blob, force_kind=i["kind"])
        if a.status != "ok" or a.stats["sha256"] != i["sha256"] or len(blob) != i["bytes"]:
            bad.append((i["id"], a.status, a.problems, a.warnings[:1]))
        assert a.stats["detectedKind"] == i["kind"], i["id"]
        if i["kind"] == "beard":
            assert a.fit.get("jawMorph") == "jawOpen", i["id"]  # every beard ships with the jaw morph
    assert not bad, bad


@needs_catalog
def test_catalogue_models_are_geometrically_distinct():
    """Guard against 150 recolours: every model's vertex/triangle/bounds signature differs from every other's."""
    items = json.loads(CATALOG.read_text())["items"]
    sigs = [
        (
            i["analysis"]["stats"]["vertices"],
            i["analysis"]["stats"]["triangles"],
            tuple(i["analysis"]["stats"]["extentsM"]),
        )
        for i in items
    ]
    assert len(set(sigs)) == len(sigs)
    assert len({i["sha256"] for i in items}) == 150
