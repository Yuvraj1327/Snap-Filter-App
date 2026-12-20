"""The untouched upload is kept, never overwritten, and is what reprocessing and validation work from."""

import io
import json
import logging

import pytest
from PIL import Image

from tests.test_admin_auto_filter import BEARD, HAIR, MOUSTACHE, A, png, upload

ORIG = "filter-originals"


def webp(path) -> bytes:
    buf = io.BytesIO()
    Image.open(path).convert("RGBA").save(buf, "WEBP", lossless=True)
    return buf.getvalue()


def originals(storage):
    return {k for k in storage.objects if k[0] == ORIG}


def test_original_png_is_stored_byte_for_byte_apart_from_the_optimised_webp(client, admin, storage):
    data = png(HAIR)
    body = upload(client, admin, data).json()
    path = body["original_path"]
    assert path.startswith(f"{body['id']}/original-") and path.endswith(".png")
    assert storage.blobs[(ORIG, path)] == data  # not re-encoded, not trimmed, not resized
    assert body["asset_path"].endswith(".webp") and body["asset_path"] != path
    assert storage.blobs[("filter-assets", body["asset_path"])] != data
    assert (ORIG, path) in storage.objects and ("filter-assets", path) not in storage.objects


def test_original_webp_keeps_its_format(client, admin, storage):
    data = webp(BEARD)
    res = client.post(
        f"{A}/filters/auto", params={"filename": "b.webp"}, content=data, headers={**admin.headers, "Content-Type": "image/webp"}
    )
    path = res.json()["original_path"]
    assert path.endswith(".webp") and storage.blobs[(ORIG, path)] == data


def test_original_is_not_exposed_to_customers(client, admin, customer):
    fid = upload(client, admin, png(HAIR)).json()["id"]
    client.post(f"{A}/filters/{fid}/enable", headers=admin.headers)
    item = client.get("/api/v1/filters", headers=customer.headers).json()["items"][0]
    assert "original_path" not in item and "asset_meta" not in item
    assert "original" not in json.dumps(client.get(f"/api/v1/filters/{fid}/asset", headers=customer.headers).json())


def test_original_path_cannot_be_set_through_the_api(client, admin):
    fid = upload(client, admin, png(HAIR)).json()["id"]
    res = client.patch(f"{A}/filters/{fid}", json={"original_path": f"{fid}/original-evil.png"}, headers=admin.headers)
    assert res.status_code == 422


def test_reprocess_never_touches_the_original_and_replaces_only_optimised_files(client, admin, storage):
    data = png(HAIR)
    first = upload(client, admin, data).json()
    original_key = (ORIG, first["original_path"])
    removed_before = len(storage.removed)

    again = client.post(f"{A}/filters/{first['id']}/reprocess", headers=admin.headers)
    assert again.status_code == 200, again.text
    new = again.json()

    assert new["original_path"] == first["original_path"]
    assert storage.blobs[original_key] == data and original_key in storage.objects
    assert original_key not in storage.removed
    for field in ("asset_path", "thumbnail_path", "preview_path"):
        assert new[field] != first[field]  # fresh names: no overwrite, the old file stayed valid until the swap
        bucket = "filter-assets" if field == "asset_path" else "filter-previews"
        assert (bucket, new[field]) in storage.objects
        assert (bucket, first[field]) not in storage.objects  # old optimised files are cleaned up
    assert len(storage.removed) == removed_before + 3
    assert all(bucket != ORIG for bucket, _ in storage.removed)
    assert new["name"] == first["name"] and new["category_id"] == first["category_id"]
    assert new["asset_meta"]["reprocessed"] == 1 and new["placement"] == first["placement"]
    # and again: still the very same original
    client.post(f"{A}/filters/{first['id']}/reprocess", headers=admin.headers)
    assert storage.blobs[original_key] == data
    assert len(originals(storage)) == 1


def test_storage_refuses_overwriting_so_nothing_can_silently_replace_an_original(storage):
    storage.upload(ORIG, "x/original-1.png", b"a", "image/png")
    with pytest.raises(Exception, match="already exists"):
        storage.upload(ORIG, "x/original-1.png", b"b", "image/png")
    assert storage.blobs[(ORIG, "x/original-1.png")] == b"a"


def test_reprocess_keeps_availability_and_a_confirmed_type(client, admin):
    body = upload(client, admin, png(MOUSTACHE), "mystery.png").json()
    assert body["placement_status"] == "needs_review"
    fixed = client.patch(f"{A}/filters/{body['id']}", json={"kind": "hair"}, headers=admin.headers).json()
    assert fixed["asset_meta"]["kind_overridden"] is True
    assert client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers).status_code == 200

    again = client.post(f"{A}/filters/{body['id']}/reprocess", headers=admin.headers).json()
    assert again["is_active"] is True and again["kind"] == "hair" and again["placement_status"] == "ok"
    assert again["category_name"] == "Hairstyles" or again["category_id"] == fixed["category_id"]
    flipped = client.post(f"{A}/filters/{body['id']}/reprocess?kind=beard", headers=admin.headers).json()
    assert flipped["kind"] == "beard" and flipped["placement"]["kind"] == "beard"


def test_failed_reprocess_changes_nothing_and_leaves_no_orphans(client, admin, storage):
    first = upload(client, admin, png(HAIR)).json()
    objects = set(storage.objects)
    storage.fail_uploads_after = storage._uploads + 1  # the asset uploads, the thumbnail fails
    res = client.post(f"{A}/filters/{first['id']}/reprocess", headers=admin.headers)
    assert res.status_code == 502
    storage.fail_uploads_after = None
    assert storage.objects == objects  # the asset made by the failed run was removed again
    after = client.get(f"{A}/filters/{first['id']}", headers=admin.headers).json()
    assert after["asset_path"] == first["asset_path"] and after["original_path"] == first["original_path"]


def test_reprocess_of_a_filter_without_original_is_refused(client, admin, make_category, make_filter):
    fid = make_filter(make_category("Old"), "Old filter")
    res = client.post(f"{A}/filters/{fid}/reprocess", headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "no_original"
    assert client.post(f"{A}/filters/{fid}/reprocess").status_code == 401


def test_reprocess_when_the_original_file_went_missing(client, admin, storage):
    body = upload(client, admin, png(HAIR)).json()
    storage.objects.discard((ORIG, body["original_path"]))
    storage.blobs.pop((ORIG, body["original_path"]))
    res = client.post(f"{A}/filters/{body['id']}/reprocess", headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "no_original"


def test_reprocess_is_admin_only(client, customer):
    assert client.post(f"{A}/filters/00000000-0000-0000-0000-000000000000/reprocess", headers=customer.headers).status_code == 403


def test_deleting_the_filter_is_the_only_thing_that_removes_the_original(client, admin, storage):
    body = upload(client, admin, png(HAIR)).json()
    key = (ORIG, body["original_path"])
    client.post(f"{A}/filters/{body['id']}/reprocess", headers=admin.headers)
    client.patch(f"{A}/filters/{body['id']}", json={"name": "Renamed"}, headers=admin.headers)
    assert key in storage.objects
    assert client.delete(f"{A}/filters/{body['id']}", headers=admin.headers).status_code == 204
    assert originals(storage) == set()
    assert storage.objects == set()


# ------------------------------------------------------------------ validation gates
def corrupt(db, fid, placement):
    db.execute("update public.filters set placement = %s::jsonb where id = %s", [json.dumps(placement), fid])


def test_uncertain_type_cannot_be_published_until_confirmed(client, admin):
    body = upload(client, admin, png(MOUSTACHE), "mystery.png").json()
    assert body["placement_status"] == "needs_review"
    refused = client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers)
    assert refused.status_code == 422 and refused.json()["error"]["code"] == "kind_not_confirmed"

    # Sending the SAME type is the "yes, I checked, this is right" answer.
    ok = client.patch(f"{A}/filters/{body['id']}", json={"kind": body["kind"]}, headers=admin.headers).json()
    assert ok["placement_status"] == "ok" and ok["asset_meta"]["needs_review"] is False
    assert ok["placement"]["kind_confidence"] == 1.0 and ok["asset_meta"]["kind_overridden"] is True
    assert ok["placement"]["kind"] == body["kind"] and ok["preview_path"] == body["preview_path"]  # nothing redrawn
    assert client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers).status_code == 200


def test_confident_detection_and_explicit_kind_publish_directly(client, admin):
    sure = upload(client, admin, png(HAIR)).json()
    assert sure["placement_status"] == "ok"
    assert client.post(f"{A}/filters/{sure['id']}/enable", headers=admin.headers).status_code == 200
    forced = upload(client, admin, png(MOUSTACHE), "m.png", kind="beard").json()
    assert forced["placement_status"] == "ok" and forced["asset_meta"]["kind_overridden"] is True
    assert client.post(f"{A}/filters/{forced['id']}/enable", headers=admin.headers).status_code == 200


@pytest.mark.parametrize(
    "mutate",
    [
        lambda p: {**p, "v": 1},
        lambda p: {k: v for k, v in p.items() if k != "anchor"},
        lambda p: {**p, "target": 99},
        lambda p: {**p, "ref_w": 0},
        lambda p: {**p, "kind": "hat"},
        lambda p: {**p, "anchor": [0.5, 7]},
        lambda p: {**p, "aspect": "tall"},
        lambda p: {},
    ],
)
def test_filter_with_invalid_placement_cannot_be_published_and_is_not_served(client, admin, customer, db, mutate):
    body = upload(client, admin, png(HAIR)).json()
    corrupt(db, body["id"], mutate(body["placement"]))
    seen = client.get(f"{A}/filters/{body['id']}", headers=admin.headers).json()
    assert seen["placement_status"] == "invalid"
    res = client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "placement_invalid"
    # Reprocessing repairs it from the original, and then it can be published.
    fixed = client.post(f"{A}/filters/{body['id']}/reprocess", headers=admin.headers).json()
    assert fixed["placement_status"] == "ok" and fixed["placement"] == body["placement"]
    assert client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers).status_code == 200


def test_auto_filter_with_missing_placement_is_invalid(client, admin, db):
    body = upload(client, admin, png(HAIR)).json()
    db.execute("update public.filters set placement = null where id = %s", [body["id"]])
    assert client.get(f"{A}/filters/{body['id']}", headers=admin.headers).json()["placement_status"] == "invalid"
    assert client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers).status_code == 422


def test_customers_never_receive_a_broken_placement_and_it_is_logged(client, admin, customer, db, caplog):
    body = upload(client, admin, png(HAIR)).json()
    client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers)
    corrupt(db, body["id"], {**body["placement"], "target": 99})  # went bad after publishing
    with caplog.at_level(logging.WARNING):
        item = client.get("/api/v1/filters", headers=customer.headers).json()["items"][0]
    assert item["placement"] is None and item["name"] == body["name"]  # the app falls back to its built-in layout
    assert "invalid placement" in caplog.text


def test_hand_made_filters_are_not_subject_to_the_new_gates(client, admin, make_category, make_filter, db):
    fid = make_filter(make_category("Old"), "Old filter")
    db.execute("update public.filters set asset_path = %s, thumbnail_path = %s where id = %s", [f"{fid}/a.webp", f"{fid}/t.webp", fid])
    res = client.post(f"{A}/filters/{fid}/enable", headers=admin.headers)
    assert res.status_code == 200 and res.json()["placement_status"] == "none"
