"""Upload-only filter workflow: picture in -> detected, optimised, aligned, inactive filter out."""

import io
from pathlib import Path

import pytest
from PIL import Image

A = "/api/v1/admin"
ROOT = Path(__file__).resolve().parents[2]
HAIR = ROOT / "mobile" / "assets" / "filters" / "hairstyles" / "classic_short.webp"
BEARD = ROOT / "mobile" / "assets" / "filters" / "beards" / "full_beard.webp"
MOUSTACHE = ROOT / "mobile" / "assets" / "filters" / "beards" / "mustache.webp"


def png(path: Path) -> bytes:
    buf = io.BytesIO()
    Image.open(path).convert("RGBA").save(buf, "PNG")
    return buf.getvalue()


def upload(client, admin, data: bytes, filename="classic_short.png", **params):
    return client.post(
        f"{A}/filters/auto",
        params={"filename": filename, **params},
        content=data,
        headers={**admin.headers, "Content-Type": "image/png"},
    )


def test_picture_in_filter_out_with_no_manual_alignment(client, admin, storage, db):
    res = upload(client, admin, png(HAIR), "classic_short.png")
    assert res.status_code == 201, res.text
    body = res.json()

    assert body["name"] == "Classic Short"  # suggested from the file name
    assert body["kind"] == "hair" and body["category_name"] == "Hairstyles"
    assert body["is_active"] is False  # nothing reaches customers until it is published
    assert body["placement"]["v"] == 2 and body["placement"]["kind"] == "hair"
    assert {"anchor", "ref_w", "ref", "target", "aspect"} <= body["placement"].keys()
    assert body["asset_meta"]["auto"] is True and body["asset_meta"]["needs_review"] is False
    assert body["thumbnail_url"] and body["preview_url"]

    fid = body["id"]
    for field, bucket in (("asset_path", "filter-assets"), ("thumbnail_path", "filter-previews"), ("preview_path", "filter-previews")):
        assert body[field].startswith(f"{fid}/")
        blob = storage.blobs[(bucket, body[field])]
        assert Image.open(io.BytesIO(blob)).format == "WEBP"
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 1


def test_publish_makes_it_visible_with_its_placement_in_the_customer_list(client, admin, customer):
    fid = upload(client, admin, png(BEARD), "full_beard.png").json()["id"]
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0  # draft is hidden
    assert client.post(f"{A}/filters/{fid}/enable", headers=admin.headers).status_code == 200

    items = client.get("/api/v1/filters", headers=customer.headers).json()["items"]
    assert len(items) == 1
    assert items[0]["kind"] == "beard" and items[0]["category_name"] == "Beards"
    assert items[0]["placement"]["style"] == "full"
    assert "asset_meta" not in items[0] and "asset_path" not in items[0]  # internals stay internal
    assert client.get(f"/api/v1/filters/{fid}/asset", headers=customer.headers).status_code == 200


def test_existing_matching_category_is_reused_not_duplicated(client, admin, make_category):
    existing = make_category("My Hair Styles")
    body = upload(client, admin, png(HAIR)).json()
    assert body["category_id"] == str(existing)
    again = upload(client, admin, png(HAIR), "second.png").json()
    assert again["category_id"] == str(existing)
    cats = client.get(f"{A}/categories", headers=admin.headers).json()
    assert [c["name"] for c in cats["items"]] == ["My Hair Styles"]


def test_name_and_kind_can_be_given_and_kind_overrides_detection(client, admin):
    body = upload(client, admin, png(HAIR), "x.png", name="Fancy Cut", kind="beard").json()
    assert body["name"] == "Fancy Cut" and body["kind"] == "beard" and body["category_name"] == "Beards"
    assert body["asset_meta"]["needs_review"] is False


def test_uncertain_detection_is_flagged_and_one_tap_correction_swaps_placement_and_category(client, admin, storage):
    body = upload(client, admin, png(MOUSTACHE), "mystery.png").json()
    before_preview = storage.blobs[("filter-previews", body["preview_path"])]
    assert body["asset_meta"]["needs_review"] is True
    assert any("Not sure" in w for w in body["asset_meta"]["warnings"])
    before = body["placement"]

    fixed = client.patch(f"{A}/filters/{body['id']}", json={"kind": "hair"}, headers=admin.headers).json()
    assert fixed["kind"] == "hair" and fixed["category_name"] == "Hairstyles"
    # The preview and thumbnail were redrawn for the corrected type; the old ones are gone.
    assert fixed["preview_path"] != body["preview_path"] and fixed["thumbnail_path"] != body["thumbnail_path"]
    assert fixed["asset_path"] == body["asset_path"]
    assert ("filter-previews", body["preview_path"]) in storage.removed
    assert ("filter-previews", body["preview_path"]) not in storage.objects
    assert Image.open(io.BytesIO(storage.blobs[("filter-previews", fixed["preview_path"])])).format == "WEBP"
    assert storage.blobs[("filter-previews", fixed["preview_path"])] != before_preview
    assert fixed["placement"]["kind"] == "hair" and fixed["placement"] != before
    assert fixed["asset_meta"]["needs_review"] is False
    assert fixed["asset_meta"]["alternative_placement"] == before  # and it can be swapped back
    back = client.patch(f"{A}/filters/{body['id']}", json={"kind": "beard"}, headers=admin.headers).json()
    assert back["placement"] == before


def test_kind_change_keeps_an_explicitly_chosen_category(client, admin, make_category):
    other = make_category("Special")
    fid = upload(client, admin, png(HAIR)).json()["id"]
    res = client.patch(f"{A}/filters/{fid}", json={"kind": "beard", "category_id": str(other)}, headers=admin.headers)
    assert res.json()["category_id"] == str(other) and res.json()["kind"] == "beard"


@pytest.mark.parametrize(
    ("data", "code"),
    [
        (b"", "empty_file"),
        (b"plain text", "not_an_image"),
    ],
)
def test_rejected_pictures_create_nothing(client, admin, storage, db, data, code):
    res = upload(client, admin, data)
    assert res.status_code == 422 and res.json()["error"]["code"] == code
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 0
    assert storage.objects == set()


def test_picture_without_transparency_is_rejected_with_advice(client, admin):
    buf = io.BytesIO()
    Image.new("RGB", (300, 300), (80, 60, 40)).save(buf, "PNG")
    res = upload(client, admin, buf.getvalue())
    assert res.status_code == 422 and res.json()["error"]["code"] == "no_transparency"
    assert "transparent" in res.json()["error"]["message"]


def test_oversized_body_is_refused_with_413(client, admin):
    res = upload(client, admin, b"\x00" * (8 * 1024 * 1024 + 1))
    assert res.status_code == 413 and res.json()["error"]["code"] == "file_too_large"


def test_failed_storage_leaves_no_row_and_no_orphan_files(client, admin, storage, db):
    storage.fail_uploads_after = 1  # the asset uploads, the thumbnail fails
    res = upload(client, admin, png(HAIR))
    assert res.status_code == 502
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 0
    assert storage.objects == set()  # the asset that did upload was cleaned up


def test_only_admins_can_use_it(client, customer):
    res = client.post(
        f"{A}/filters/auto",
        params={"filename": "a.png"},
        content=png(HAIR),
        headers={**customer.headers, "Content-Type": "image/png"},
    )
    assert res.status_code == 403
    assert client.post(f"{A}/filters/auto", params={"filename": "a.png"}, content=b"x").status_code == 401


def test_filters_without_placement_still_work_everywhere(client, admin, customer, make_category, make_filter):
    """Existing (manually created) filters have no kind/placement: nothing about them changes."""
    fid = make_filter(make_category("Old"), "Old filter", is_active=True)
    item = client.get("/api/v1/filters", headers=customer.headers).json()["items"][0]
    assert item["kind"] is None and item["placement"] is None
    assert client.get(f"{A}/filters/{fid}", headers=admin.headers).json()["placement"] is None
    assert client.patch(f"{A}/filters/{fid}", json={"name": "Renamed"}, headers=admin.headers).json()["name"] == "Renamed"
    # Asking to classify an unanalysed filter just records the type (no placement to swap).
    res = client.patch(f"{A}/filters/{fid}", json={"kind": "hair"}, headers=admin.headers).json()
    assert res["kind"] == "hair" and res["placement"] is None


def test_failed_redraw_changes_nothing(client, admin, storage):
    body = upload(client, admin, png(MOUSTACHE), "mystery.png").json()
    storage.fail_uploads_after = storage._uploads  # the redraw's first upload fails
    res = client.patch(f"{A}/filters/{body['id']}", json={"kind": "hair"}, headers=admin.headers)
    assert res.status_code == 502
    again = client.get(f"{A}/filters/{body['id']}", headers=admin.headers).json()
    assert again["kind"] == "beard" and again["preview_path"] == body["preview_path"]
    assert ("filter-previews", body["preview_path"]) in storage.objects
