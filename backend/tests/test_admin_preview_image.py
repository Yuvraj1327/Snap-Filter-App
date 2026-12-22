"""A realistic human preview picture is stored beside a filter's model: WebP, square, replaceable without touching the GLB."""

import io

from PIL import Image

from tests.glb_helpers import cap_on_skull, make_glb

A = "/api/v1/admin"
HAIR = make_glb(cap_on_skull())
GLB = {"Content-Type": "model/gltf-binary"}


def picture(fmt="PNG", size=(900, 700), colour=(120, 90, 70)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", size, colour).save(buf, fmt)
    return buf.getvalue()


def create(client, admin) -> dict:
    res = client.post(
        f"{A}/filters/auto-3d", params={"filename": "classic_short.glb", "kind": "hair"}, content=HAIR, headers={**admin.headers, **GLB}
    )
    assert res.status_code == 201, res.text
    return res.json()


def put(client, admin, fid, data: bytes, mime="image/png"):
    return client.put(f"{A}/filters/{fid}/preview-image", content=data, headers={**admin.headers, "Content-Type": mime})


def test_portrait_is_optimised_to_square_webp_and_the_model_is_untouched(client, admin, storage):
    before = create(client, admin)
    fid = before["id"]
    res = put(client, admin, fid, picture())
    assert res.status_code == 200, res.text
    body = res.json()
    thumb = Image.open(io.BytesIO(storage.blobs[("filter-previews", body["thumbnail_path"])]))
    preview = Image.open(io.BytesIO(storage.blobs[("filter-previews", body["preview_path"])]))
    assert thumb.format == "WEBP" and thumb.size == (384, 384)
    assert preview.format == "WEBP" and preview.size == (700, 700)  # never upscaled: the shorter side of the 900 x 700 source
    # The 3D model, its measurements and availability are exactly what they were.
    for key in ("asset_path", "model_sha256", "model_bytes", "kind", "is_active", "name"):
        assert body[key] == before[key]
    assert storage.blobs[("filter-assets", body["asset_path"])] == HAIR
    assert body["model_meta"]["thumbnail"] == "human_preview" and body["model_meta"]["fit"] == before["model_meta"]["fit"]
    assert body["thumbnail_path"] != before["thumbnail_path"]


def test_replacing_the_preview_removes_the_old_files_only(client, admin, storage):
    first = put(client, admin, create(client, admin)["id"], picture()).json()
    second = put(client, admin, first["id"], picture("JPEG", (600, 600), (10, 20, 30)), "image/jpeg").json()
    assert ("filter-previews", first["thumbnail_path"]) not in storage.blobs
    assert ("filter-previews", first["preview_path"]) not in storage.blobs
    assert ("filter-previews", second["thumbnail_path"]) in storage.blobs
    assert ("filter-assets", second["asset_path"]) in storage.blobs


def test_a_published_filter_stays_published_and_the_app_gets_the_new_thumbnail(client, admin, customer):
    fid = create(client, admin)["id"]
    assert client.post(f"{A}/filters/{fid}/enable", headers=admin.headers).status_code == 200
    assert put(client, admin, fid, picture()).json()["is_active"] is True
    item = client.get("/api/v1/filters", params={"provider": "custom_3d"}, headers=customer.headers).json()["items"][0]
    assert item["thumbnail_url"] and item["model"]["sha256"]


def test_reprocessing_the_model_keeps_the_uploaded_portrait(client, admin):
    fid = create(client, admin)["id"]
    portrait = put(client, admin, fid, picture()).json()
    again = client.post(f"{A}/filters/{fid}/reprocess", headers=admin.headers).json()
    assert again["thumbnail_path"] == portrait["thumbnail_path"] and again["preview_path"] == portrait["preview_path"]
    assert again["model_meta"]["thumbnail"] == "human_preview"


def test_bad_pictures_are_refused_and_nothing_changes(client, admin, storage):
    created = create(client, admin)
    fid = created["id"]
    stored = dict(storage.blobs)
    for data, code in (
        (b"", "empty_file"),
        (b"not a picture at all", "not_an_image"),
        (picture(size=(100, 100)), "image_too_small"),
        (picture("GIF", (400, 400)), "unsupported_format"),
    ):
        res = put(client, admin, fid, data)
        assert res.status_code == 422 and res.json()["error"]["code"] == code, (code, res.text)
    assert storage.blobs == stored
    assert client.get(f"{A}/filters/{fid}", headers=admin.headers).json()["thumbnail_path"] == created["thumbnail_path"]


def test_oversized_and_unknown_and_non_admin(client, admin, customer):
    fid = create(client, admin)["id"]
    big = put(client, admin, fid, b"\0" * (12 * 1024 * 1024 + 1))
    assert big.status_code == 413 and big.json()["error"]["code"] == "file_too_large"
    assert put(client, admin, "00000000-0000-0000-0000-000000000000", picture()).status_code == 404
    res = client.put(f"{A}/filters/{fid}/preview-image", content=picture(), headers={**customer.headers, "Content-Type": "image/png"})
    assert res.status_code == 403
