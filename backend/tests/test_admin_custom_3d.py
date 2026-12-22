"""Custom 3D filters: GLB upload -> automatic validation/fit/previews -> publish gate -> customer catalogue."""

import hashlib
import io

import pytest
from PIL import Image

from tests.glb_helpers import cap_on_skull, chin_beard, make_glb

A = "/api/v1/admin"
GLB = {"Content-Type": "model/gltf-binary"}


def upload(client, admin, data: bytes, filename="classic_short.glb", kind="hair", **params):
    return client.post(
        f"{A}/filters/auto-3d",
        params={"filename": filename, "kind": kind, **params},
        content=data,
        headers={**admin.headers, **GLB},
    )


HAIR = make_glb(cap_on_skull())
BEARD = make_glb(chin_beard())


def test_glb_in_filter_out_with_no_manual_alignment(client, admin, storage, db):
    res = upload(client, admin, HAIR)
    assert res.status_code == 201, res.text
    body = res.json()
    assert body["provider"] == "custom_3d" and body["kind"] == "hair" and body["category_name"] == "Hairstyles"
    assert body["name"] == "Classic Short" and body["is_active"] is False
    assert body["lens_id"] is None and body["placement"] is None  # no Lens, no 2D placement
    meta = body["model_meta"]
    assert meta["status"] == "ok" and meta["fit"]["offsetCm"] == [0.0, 2.7, -4.2] and meta["fit"]["modelScale"] == 1.0
    assert body["model_sha256"] == hashlib.sha256(HAIR).hexdigest() and body["model_bytes"] == len(HAIR)
    assert body["thumbnail_url"] and body["preview_url"]
    fid = body["id"]
    assert storage.blobs[("filter-assets", body["asset_path"])] == HAIR  # the upload is stored byte for byte
    assert body["asset_path"].startswith(f"{fid}/") and body["asset_path"].endswith(".glb")
    for field in ("thumbnail_path", "preview_path"):
        assert Image.open(io.BytesIO(storage.blobs[("filter-previews", body[field])])).format == "WEBP"
    assert db.execute("select provider, model_meta ->> 'status' as s from public.filters").fetchone() == {
        "provider": "custom_3d",
        "s": "ok",
    }


def test_beard_goes_to_beards_with_chin_fit(client, admin):
    body = upload(client, admin, BEARD, "van_dyke.glb", kind="beard").json()
    assert body["category_name"] == "Beards" and body["name"] == "Van Dyke"
    assert body["model_meta"]["fit"]["adaptChin"] is True


def test_draft_is_hidden_then_published_with_its_model_for_the_app(client, admin, customer, storage):
    fid = upload(client, admin, HAIR).json()["id"]
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0
    assert client.get(f"/api/v1/filters/{fid}", headers=customer.headers).status_code == 404
    assert client.post(f"{A}/filters/{fid}/enable", headers=admin.headers).status_code == 200

    items = client.get("/api/v1/filters", headers=customer.headers).json()["items"]
    assert len(items) == 1
    item = items[0]
    assert item["provider"] == "custom_3d" and item["kind"] == "hair"
    assert item["model"]["sha256"] == hashlib.sha256(HAIR).hexdigest() and item["model"]["bytes"] == len(HAIR)
    assert item["model"]["fit"]["occluders"] and item["model"]["triangles"] > 0
    assert (
        "model_meta" not in item and "problems" not in item["model"] and "warnings" not in item["model"]
    )  # internals stay internal
    access = client.get(f"/api/v1/filters/{fid}/asset", headers=customer.headers)
    assert access.status_code == 200 and access.json()["url"]

    assert (
        client.get("/api/v1/filters", params={"provider": "custom_3d"}, headers=customer.headers).json()["total"] == 1
    )
    assert (
        client.get("/api/v1/filters", params={"provider": "overlay_2d"}, headers=customer.headers).json()["total"] == 0
    )
    assert client.post(f"{A}/filters/{fid}/disable", headers=admin.headers).status_code == 200
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0


def test_2d_filters_have_no_model_block(client, customer, make_category, make_filter):
    make_filter(make_category("Hair"), "Old", is_active=True)
    item = client.get("/api/v1/filters", headers=customer.headers).json()["items"][0]
    assert item["provider"] == "overlay_2d" and item["model"] is None


# ------------------------------------------------------------------------------------- refusals
def test_invalid_files_are_refused_and_leave_nothing_behind(client, admin, storage, db):
    for blob, fragment in (
        (b"just some text pretending to be a model", "wrong magic"),
        (make_glb(cap_on_skull(), truncate=5), "file size"),
    ):
        res = upload(client, admin, blob)
        assert (
            res.status_code == 422
            and res.json()["error"]["code"] == "model_invalid"
            and fragment in res.json()["error"]["message"]
        )
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 0
    assert not storage.blobs


def test_filing_a_beard_under_hairstyles_is_refused(client, admin):
    res = upload(client, admin, BEARD, kind="hair")
    assert res.status_code == 422 and res.json()["error"]["code"] == "kind_mismatch"
    res = upload(client, admin, HAIR, kind="beard")
    assert res.status_code == 422 and res.json()["error"]["code"] == "kind_mismatch"


def test_oversized_upload_is_rejected(client, admin):
    res = client.post(
        f"{A}/filters/auto-3d",
        params={"filename": "big.glb", "kind": "hair"},
        content=b"\0" * (8 * 1024 * 1024 + 1),
        headers={**admin.headers, **GLB},
    )
    assert res.status_code == 413 and res.json()["error"]["code"] == "file_too_large"


def test_only_admins_can_upload(client, customer):
    res = client.post(
        f"{A}/filters/auto-3d",
        params={"filename": "a.glb", "kind": "hair"},
        content=HAIR,
        headers={**customer.headers, **GLB},
    )
    assert res.status_code == 403


def test_kind_is_required(client, admin):
    res = client.post(
        f"{A}/filters/auto-3d", params={"filename": "a.glb"}, content=HAIR, headers={**admin.headers, **GLB}
    )
    assert res.status_code == 422


def test_a_model_that_needs_review_is_stored_but_cannot_be_published(client, admin, customer, db):
    floating = make_glb([(x, y + 0.25, z) for x, y, z in cap_on_skull()])
    body = upload(client, admin, floating).json()
    assert body["model_meta"]["status"] == "needs_review"
    refused = client.post(f"{A}/filters/{body['id']}/enable", headers=admin.headers)
    assert refused.status_code == 422 and refused.json()["error"]["code"] == "model_not_ready"
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0
    # the database refuses it too, even if the API were bypassed
    with pytest.raises(Exception, match="filters_custom3d_live_ready"):
        db.execute("update public.filters set is_active = true where id = %s", [body["id"]])


def test_a_custom_3d_filter_cannot_carry_a_lens(client, admin, make_category):
    res = client.post(
        f"{A}/filters",
        json={
            "category_id": str(make_category("C")),
            "name": "x",
            "provider": "custom_3d",
            "lens_id": "l",
            "lens_group_id": "g",
        },
        headers=admin.headers,
    )
    assert res.status_code == 422


def test_a_draft_without_a_model_cannot_be_enabled(client, admin, make_category):
    made = client.post(
        f"{A}/filters",
        json={"category_id": str(make_category("C")), "name": "Empty", "provider": "custom_3d"},
        headers=admin.headers,
    ).json()
    res = client.post(f"{A}/filters/{made['id']}/enable", headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "filter_not_ready"


# ------------------------------------------------------------------------------------- maintenance
def test_reprocess_remeasures_the_stored_model_without_touching_it(client, admin, storage):
    first = upload(client, admin, HAIR).json()
    again = client.post(f"{A}/filters/{first['id']}/reprocess", headers=admin.headers)
    assert again.status_code == 200, again.text
    body = again.json()
    assert body["asset_path"] == first["asset_path"] and storage.blobs[("filter-assets", body["asset_path"])] == HAIR
    assert body["thumbnail_path"] != first["thumbnail_path"]  # redrawn under a new name
    assert ("filter-previews", first["thumbnail_path"]) not in storage.blobs  # the old picture is cleaned up


def test_delete_removes_the_model_and_previews(client, admin, storage):
    body = upload(client, admin, HAIR).json()
    assert client.delete(f"{A}/filters/{body['id']}", headers=admin.headers).status_code == 204
    assert not storage.blobs


def test_a_2d_upload_still_works_next_to_3d(client, admin, make_category):
    # the existing 2D flow is unaffected: a 2D filter is created and stays overlay_2d
    made = client.post(
        f"{A}/filters", json={"category_id": str(make_category("C")), "name": "Plain"}, headers=admin.headers
    ).json()
    assert made["provider"] == "overlay_2d" and made["model_meta"] is None


# ------------------------------------------------------------------------------------- migration
def test_custom_3d_migration_rolls_back_cleanly_and_can_be_reapplied(db, make_category):
    from tests.conftest import MIGRATIONS, ROOT

    up = next(m for m in MIGRATIONS if m.name == "20261222100000_custom_3d_models.sql").read_text()
    down = (ROOT / "supabase" / "rollback" / "20261222100000_custom_3d_models_down.sql").read_text()
    cat = make_category("Hair")
    import uuid

    fid = uuid.uuid4()
    db.execute(
        "insert into public.filters (id, category_id, name, provider, asset_path, thumbnail_path, model_sha256, model_meta, is_active) "
        "values (%s, %s, 'M', 'custom_3d', %s, %s, %s, '{\"status\":\"ok\"}', true)",
        [fid, cat, f"{fid}/m.glb", f"{fid}/t.webp", "a" * 64],
    )
    try:
        db.execute(down)
        cols = {
            r["column_name"]
            for r in db.execute(
                "select column_name from information_schema.columns where table_name = 'filters' and table_schema = 'public'"
            ).fetchall()
        }
        assert not {"model_meta", "model_sha256", "model_bytes"} & cols
        row = db.execute("select provider, is_active from public.filters where name = 'M'").fetchone()
        assert row == {"provider": "model_3d", "is_active": False}  # kept as an inactive draft, not deleted
        with pytest.raises(Exception, match="filters_provider_valid"):
            db.execute("update public.filters set provider = 'custom_3d' where name = 'M'")
    finally:
        db.execute("update public.filters set provider = 'model_3d' where provider = 'custom_3d'")
        db.execute(up)
    db.execute("update public.filters set provider = 'custom_3d' where name = 'M'")  # allowed again after re-applying


def test_constraints_reject_malformed_hashes(db, make_category):
    cat = make_category("Hair")
    with pytest.raises(Exception, match="filters_model_sha256_format"):
        db.execute(
            "insert into public.filters (category_id, name, provider, model_sha256) values (%s, 'x', 'custom_3d', 'nothex')",
            [cat],
        )
