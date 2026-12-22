"""Hairstyles and Beards & Moustaches management: real counts, kind-scoped lists, duplicate prevention, the beard/moustache label,
publish gates, typed-name delete confirmation, role-based access, and the existing upload workflows left untouched."""

import io
import json
import uuid

import pytest
from PIL import Image

from tests.glb_helpers import cap_on_skull, chin_beard, make_glb

A = "/api/v1/admin"
GLB = {"Content-Type": "model/gltf-binary"}


def hair(n=40) -> bytes:
    return make_glb(cap_on_skull(n))


def beard(n=40) -> bytes:
    return make_glb(chin_beard(n))


def up(client, admin, section, data, filename="classic_short.glb", **params):
    return client.post(
        f"{A}/{section}/upload-3d",
        params={"filename": filename, **params},
        content=data,
        headers={**admin.headers, **GLB},
    )


def portrait() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (800, 800), (120, 90, 70)).save(buf, "PNG")
    return buf.getvalue()


# ----------------------------------------------------------------------------------------- access
@pytest.mark.parametrize("section", ["hairstyles", "beard-styles"])
def test_only_admins_reach_the_style_endpoints(client, customer, admin, section):
    for path in (f"{A}/{section}", f"{A}/{section}/summary", f"{A}/{section}/{uuid.uuid4()}"):
        assert client.get(path).status_code == 401
        assert client.get(path, headers=customer.headers).status_code == 403
    assert up(client, customer, section, hair()).status_code == 403
    assert client.patch(f"{A}/{section}/{uuid.uuid4()}", json={"name": "x"}, headers=customer.headers).status_code == 403
    assert client.post(f"{A}/{section}/{uuid.uuid4()}/publish", headers=customer.headers).status_code == 403
    assert client.delete(f"{A}/{section}/{uuid.uuid4()}", params={"confirm_name": "x"}, headers=customer.headers).status_code == 403
    assert client.get(f"{A}/{section}/summary", headers=admin.headers).status_code == 200


def test_a_disabled_admin_is_refused(client, make_user):
    gone = make_user("gone@example.test", role="admin", is_active=False)
    assert client.get(f"{A}/hairstyles/summary", headers=gone.headers).status_code == 403


# ----------------------------------------------------------------------------------------- counts
def test_an_empty_catalogue_reports_zero_not_placeholders(client, admin):
    body = client.get(f"{A}/hairstyles/summary", headers=admin.headers).json()
    assert body["total"] == body["published"] == body["draft"] == body["unclassified_filters"] == 0
    assert body["types"] == {"models_3d": 0, "images_2d": 0, "lenses": 0}
    beards = client.get(f"{A}/beard-styles/summary", headers=admin.headers).json()
    assert beards["by_style"] == [
        {"style": "beard", "total": 0, "published": 0, "draft": 0},
        {"style": "moustache", "total": 0, "published": 0, "draft": 0},
    ]
    assert client.get(f"{A}/hairstyles", headers=admin.headers).json()["total"] == 0


def test_counts_come_from_the_database_and_are_separated_by_kind_status_and_style(
    client, admin, db, make_category, make_filter
):
    # existing data created by other workflows: a live 2D hairstyle, a 2D moustache, a hand-made filter with no type
    cat = make_category("Hairstyles")
    beards = make_category("Beards")
    live = make_filter(cat, "2D Hair", is_active=True)
    db.execute("update public.filters set kind = 'hair' where id = %s", [live])
    db.execute(
        "insert into public.filters (category_id, name, kind, provider, placement) "
        "values (%s, '2D Mustache', 'beard', 'overlay_2d', %s)",
        [beards, json.dumps({"v": 2, "kind": "beard", "style": "moustache"})],
    )
    db.execute("insert into public.filters (category_id, name) values (%s, 'Handmade')", [cat])

    assert up(client, admin, "hairstyles", hair(), "classic_short.glb").status_code == 201
    assert up(client, admin, "beard-styles", beard(), "van_dyke.glb", style="beard").status_code == 201
    assert up(client, admin, "beard-styles", beard(36), "pencil.glb", style="moustache").status_code == 201

    h = client.get(f"{A}/hairstyles/summary", headers=admin.headers).json()
    assert (h["total"], h["published"], h["draft"]) == (2, 1, 1)
    assert h["types"] == {"models_3d": 1, "images_2d": 1, "lenses": 0}
    assert h["unclassified_filters"] == 1  # reported, never silently counted as a hairstyle
    # the whole catalogue, whatever the type: 2 hair + 3 beard-kind + 1 untyped
    assert h["app_filters"] == {"total": 6, "hair": 2, "beard": 3, "unclassified": 1, "published": 1, "draft": 5,
                                "models_3d": 3, "images_2d": 3, "lenses": 0}
    assert h["without_human_photo"] == 1 and h["needs_attention"] == 0

    b = client.get(f"{A}/beard-styles/summary", headers=admin.headers).json()
    assert (b["total"], b["published"], b["draft"]) == (3, 0, 3)
    by = {s["style"]: s for s in b["by_style"]}
    assert (by["beard"]["total"], by["moustache"]["total"]) == (1, 2)  # the 2D one is a moustache by its detected style
    assert by["beard"]["total"] + by["moustache"]["total"] == b["total"]


def test_published_in_a_disabled_category_is_flagged_as_not_live(client, admin, db, make_category):
    cat = make_category("Hairstyles", is_active=False)
    fid = db.execute(
        "insert into public.filters (category_id, name, kind) values (%s, 'Hidden', 'hair') returning id", [cat]
    ).fetchone()["id"]
    db.execute(
        "update public.filters set provider='custom_3d', asset_path=id::text||'/m.glb', thumbnail_path=id::text||'/t.webp', "
        "model_sha256=repeat('a',64), model_meta='{\"status\":\"ok\"}', is_active=true where id=%s",
        [fid],
    )
    s = client.get(f"{A}/hairstyles/summary", headers=admin.headers).json()
    assert s["published"] == 1 and s["published_hidden"] == 1
    item = client.get(f"{A}/hairstyles/{fid}", headers=admin.headers).json()
    assert item["is_active"] is True and item["live"] is False and item["category_active"] is False


# ----------------------------------------------------------------------------------------- upload
def test_a_hairstyle_upload_is_a_draft_in_the_hairstyles_category(client, admin, storage, customer):
    res = up(client, admin, "hairstyles", hair())
    assert res.status_code == 201, res.text
    body = res.json()
    assert body["kind"] == "hair" and body["provider"] == "custom_3d" and body["category_name"] == "Hairstyles"
    assert body["is_active"] is False and body["live"] is False and body["style"] is None and body["name"] == "Classic Short"
    assert body["model_meta"]["status"] == "ok" and body["has_human_photo"] is False
    assert storage.blobs[("filter-assets", body["asset_path"])] == hair()  # stored byte for byte, like the existing workflow
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0  # a draft never reaches customers


def test_a_beard_defaults_to_beard_and_a_moustache_is_labelled(client, admin):
    plain = up(client, admin, "beard-styles", beard(), "full_beard.glb").json()
    assert plain["style"] == "beard" and plain["beard_style"] == "beard" and plain["kind"] == "beard"
    must = up(client, admin, "beard-styles", beard(36), "handlebar.glb", style="moustache").json()
    assert must["style"] == "moustache" and must["category_name"] == "Beards"
    listed = client.get(f"{A}/beard-styles", params={"style": "moustache"}, headers=admin.headers).json()
    assert [i["name"] for i in listed["items"]] == ["Handlebar"]


def test_unknown_styles_are_rejected(client, admin):
    assert client.get(f"{A}/beard-styles", params={"style": "mullet"}, headers=admin.headers).status_code == 422
    assert up(client, admin, "beard-styles", beard(), "x.glb", style="mullet").status_code == 422


def test_the_wrong_shape_for_the_section_is_refused_and_nothing_is_stored(client, admin, db, storage):
    res = up(client, admin, "hairstyles", beard(), "oops.glb")
    assert res.status_code == 422 and res.json()["error"]["code"] == "kind_mismatch"
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 0
    assert not storage.objects


def test_not_a_glb_is_refused(client, admin, db):
    res = up(client, admin, "hairstyles", b"definitely not a model", "x.glb")
    assert res.status_code == 422
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 0


# ----------------------------------------------------------------------------------------- duplicates
def test_the_same_name_cannot_be_added_twice_in_a_section_but_can_in_the_other(client, admin, db):
    assert up(client, admin, "hairstyles", hair(), "bob.glb").status_code == 201
    dup = up(client, admin, "hairstyles", hair(36), "BOB.glb", name="  bob ")
    assert dup.status_code == 409 and dup.json()["error"]["code"] == "duplicate_style"
    assert up(client, admin, "beard-styles", beard(), "bob.glb").status_code == 201  # a different kind of thing
    assert db.execute("select count(*) as n from public.filters where kind = 'hair'").fetchone()["n"] == 1


def test_the_same_file_cannot_be_added_twice_even_under_a_new_name(client, admin, db, storage):
    first = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    uploaded_before = len(storage.objects)
    dup = up(client, admin, "hairstyles", hair(), "another_name.glb")
    assert dup.status_code == 409 and dup.json()["error"]["code"] == "duplicate_model"
    assert dup.json()["error"]["details"]["existing_id"] == first["id"]
    assert len(storage.objects) == uploaded_before  # nothing was written for the rejected upload
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 1


def test_renaming_into_an_existing_name_is_refused(client, admin):
    a = up(client, admin, "hairstyles", hair(), "alpha.glb").json()
    b = up(client, admin, "hairstyles", hair(36), "bravo.glb").json()
    res = client.patch(f"{A}/hairstyles/{b['id']}", json={"name": "ALPHA"}, headers=admin.headers)
    assert res.status_code == 409 and res.json()["error"]["code"] == "duplicate_style"
    assert client.patch(f"{A}/hairstyles/{a['id']}", json={"name": "Alpha"}, headers=admin.headers).status_code == 200  # itself is fine


# ----------------------------------------------------------------------------------------- edit / scope
def test_edit_details_and_style(client, admin):
    item = up(client, admin, "beard-styles", beard(), "stubble.glb").json()
    res = client.patch(
        f"{A}/beard-styles/{item['id']}",
        json={"name": "Light Stubble", "description": "Short and neat", "sort_order": 4, "style": "moustache"},
        headers=admin.headers,
    )
    assert res.status_code == 200, res.text
    body = res.json()
    assert (body["name"], body["description"], body["sort_order"], body["style"]) == ("Light Stubble", "Short and neat", 4, "moustache")
    assert body["asset_path"] == item["asset_path"] and body["model_sha256"] == item["model_sha256"]  # the model is untouched
    assert client.patch(f"{A}/beard-styles/{item['id']}", json={"unknown": 1}, headers=admin.headers).status_code == 422
    hairstyle = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    res = client.patch(f"{A}/hairstyles/{hairstyle['id']}", json={"style": "moustache"}, headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "invalid_style"


def test_an_item_is_only_reachable_through_its_own_section(client, admin):
    h = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    b = up(client, admin, "beard-styles", beard(), "goatee.glb").json()
    assert client.get(f"{A}/beard-styles/{h['id']}", headers=admin.headers).status_code == 404
    assert client.get(f"{A}/hairstyles/{b['id']}", headers=admin.headers).status_code == 404
    assert client.post(f"{A}/hairstyles/{b['id']}/publish", headers=admin.headers).status_code == 404
    assert client.delete(f"{A}/hairstyles/{b['id']}", params={"confirm_name": b["name"]}, headers=admin.headers).status_code == 404
    assert client.get(f"{A}/beard-styles/{b['id']}", headers=admin.headers).status_code == 200  # nothing was deleted


def test_search_status_and_type_filters(client, admin, db, make_category):
    cat = make_category("Hairstyles")
    db.execute("insert into public.filters (category_id, name, kind, provider) values (%s, 'Flat Picture', 'hair', 'overlay_2d')", [cat])
    up(client, admin, "hairstyles", hair(), "wavy_bob.glb")
    s = lambda **p: client.get(f"{A}/hairstyles", params=p, headers=admin.headers).json()  # noqa: E731
    assert s()["total"] == 2
    assert [i["name"] for i in s(q="wavy")["items"]] == ["Wavy Bob"]
    assert [i["name"] for i in s(q="%")["items"]] == []  # LIKE wildcards are escaped
    assert s(status="published")["total"] == 0 and s(status="draft")["total"] == 2
    assert [i["name"] for i in s(provider="overlay_2d")["items"]] == ["Flat Picture"]
    assert [i["name"] for i in s(provider="custom_3d")["items"]] == ["Wavy Bob"]


# ----------------------------------------------------------------------------------------- preview photo
def test_the_realistic_portrait_is_the_thumbnail_and_flips_the_flag(client, admin):
    item = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    assert item["has_human_photo"] is False
    res = client.put(
        f"{A}/filters/{item['id']}/preview-image", content=portrait(), headers={**admin.headers, "Content-Type": "image/png"}
    )
    assert res.status_code == 200
    again = client.get(f"{A}/hairstyles/{item['id']}", headers=admin.headers).json()
    assert again["has_human_photo"] is True and again["asset_path"] == item["asset_path"]
    assert client.get(f"{A}/hairstyles/summary", headers=admin.headers).json()["without_human_photo"] == 0


# ----------------------------------------------------------------------------------------- publish
def test_publish_and_unpublish_follow_the_existing_rules(client, admin, customer):
    item = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    pub = client.post(f"{A}/hairstyles/{item['id']}/publish", headers=admin.headers)
    assert pub.status_code == 200 and pub.json()["is_active"] is True and pub.json()["live"] is True
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 1
    s = client.get(f"{A}/hairstyles/summary", headers=admin.headers).json()
    assert (s["published"], s["draft"]) == (1, 0)
    un = client.post(f"{A}/hairstyles/{item['id']}/unpublish", headers=admin.headers)
    assert un.status_code == 200 and un.json()["is_active"] is False
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0


def test_a_model_that_did_not_pass_its_analysis_cannot_be_published(client, admin, db):
    item = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    db.execute("update public.filters set model_meta = jsonb_set(model_meta, '{status}', '\"needs_review\"') where id = %s", [item["id"]])
    res = client.post(f"{A}/hairstyles/{item['id']}/publish", headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "model_not_ready"
    assert client.get(f"{A}/hairstyles/summary", headers=admin.headers).json()["needs_attention"] == 1


# ----------------------------------------------------------------------------------------- delete
def test_delete_needs_the_exact_name_and_removes_the_files(client, admin, storage, db):
    item = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    url = f"{A}/hairstyles/{item['id']}"
    for wrong in ("bob", "Another", "Bo b"):
        res = client.delete(url, params={"confirm_name": wrong}, headers=admin.headers)
        assert res.status_code == 422 and res.json()["error"]["code"] == "confirmation_mismatch"
    assert client.delete(url, headers=admin.headers).status_code == 422  # confirm_name is mandatory
    assert client.get(url, headers=admin.headers).status_code == 200  # nothing was deleted so far
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 1

    assert client.delete(url, params={"confirm_name": " Bob "}, headers=admin.headers).status_code == 204  # outer spaces do not matter
    assert client.get(url, headers=admin.headers).status_code == 404
    assert db.execute("select count(*) as n from public.filters").fetchone()["n"] == 0
    assert ("filter-assets", item["asset_path"]) in storage.removed


def test_a_deleted_item_can_be_uploaded_again(client, admin):
    item = up(client, admin, "hairstyles", hair(), "bob.glb").json()
    assert client.delete(f"{A}/hairstyles/{item['id']}", params={"confirm_name": "Bob"}, headers=admin.headers).status_code == 204
    assert up(client, admin, "hairstyles", hair(), "bob.glb").status_code == 201


# ----------------------------------------------------------------------------------------- existing workflows
def test_existing_upload_and_filter_endpoints_still_work_and_feed_the_new_sections(client, admin):
    legacy = client.post(
        f"{A}/filters/auto-3d", params={"filename": "legacy_bob.glb", "kind": "hair"}, content=hair(), headers={**admin.headers, **GLB}
    )
    assert legacy.status_code == 201
    names = [i["name"] for i in client.get(f"{A}/hairstyles", headers=admin.headers).json()["items"]]
    assert names == ["Legacy Bob"]  # one record, shown in both places
    assert client.get(f"{A}/filters", headers=admin.headers).json()["total"] == 1
    # the new section refuses the very same file the old workflow stored
    assert up(client, admin, "hairstyles", hair(), "again.glb").status_code == 409
    # and deleting through either path is consistent
    assert client.delete(f"{A}/filters/{legacy.json()['id']}", headers=admin.headers).status_code == 204
    assert client.get(f"{A}/hairstyles", headers=admin.headers).json()["total"] == 0


# ----------------------------------------------------------------------------------------- migration
def test_beard_style_migration_rolls_back_cleanly_and_can_be_reapplied(db, make_category):
    from tests.conftest import MIGRATIONS, ROOT

    up_sql = next(m for m in MIGRATIONS if m.name == "20261223100000_beard_style.sql").read_text()
    down_sql = (ROOT / "supabase" / "rollback" / "20261223100000_beard_style_down.sql").read_text()
    cat = make_category("Beards")
    db.execute("insert into public.filters (category_id, name, kind, beard_style) values (%s, 'M', 'beard', 'moustache')", [cat])
    with pytest.raises(Exception, match="filters_beard_style_valid"):
        db.execute("update public.filters set beard_style = 'mullet' where name = 'M'")
    try:
        db.execute(down_sql)
        cols = {
            r["column_name"]
            for r in db.execute(
                "select column_name from information_schema.columns where table_name = 'filters' and table_schema = 'public'"
            ).fetchall()
        }
        assert "beard_style" not in cols
        assert db.execute("select kind from public.filters where name = 'M'").fetchone() == {"kind": "beard"}  # the row is kept
    finally:
        db.execute(up_sql)
    db.execute("update public.filters set beard_style = 'moustache' where name = 'M'")


# ------------------------------------------------------------------ filters that have no type yet
def _untyped(db, make_category, make_filter, name="Handmade", **kw):
    return make_filter(make_category(f"Cat {name}"), name, **kw)


def test_unclassified_filters_are_listed_with_their_real_data(client, admin, db, make_category, make_filter):
    a = _untyped(db, make_category, make_filter, "Sunglasses", is_active=True)
    _untyped(db, make_category, make_filter, "Hat", is_active=False)
    assert up(client, admin, "hairstyles", hair()).status_code == 201  # typed: must not be listed

    page = client.get(f"{A}/hairstyles/unclassified", headers=admin.headers).json()
    assert page["total"] == 2 and {i["name"] for i in page["items"]} == {"Sunglasses", "Hat"}
    assert all(i["kind"] is None for i in page["items"])
    only = client.get(f"{A}/beard-styles/unclassified", params={"status": "published"}, headers=admin.headers).json()
    assert [i["id"] for i in only["items"]] == [str(a)]
    assert client.get(f"{A}/hairstyles/unclassified", params={"q": "hat"}, headers=admin.headers).json()["total"] == 1


def test_classifying_only_sets_the_type_and_moves_the_counts(client, admin, db, make_category, make_filter):
    fid = _untyped(db, make_category, make_filter, "Old Crop", is_active=True)
    r = client.post(f"{A}/hairstyles/unclassified/{fid}/classify", headers=admin.headers)
    assert r.status_code == 200 and r.json()["kind"] == "hair" and r.json()["is_active"] is True
    s = client.get(f"{A}/hairstyles/summary", headers=admin.headers).json()
    assert (s["total"], s["published"], s["unclassified_filters"]) == (1, 1, 0)
    assert s["app_filters"]["hair"] == 1 and s["app_filters"]["unclassified"] == 0

    m = _untyped(db, make_category, make_filter, "Pencil", is_active=False, with_assets=False)
    r = client.post(f"{A}/beard-styles/unclassified/{m}/classify", json={"style": "moustache"}, headers=admin.headers)
    assert r.status_code == 200 and r.json()["style"] == "moustache"
    b = client.get(f"{A}/beard-styles/summary", headers=admin.headers).json()
    assert {x["style"]: x["total"] for x in b["by_style"]} == {"beard": 0, "moustache": 1}


def test_a_typed_filter_cannot_be_reclassified_and_duplicates_are_refused(client, admin, db, make_category, make_filter):
    typed = up(client, admin, "hairstyles", hair()).json()
    r = client.post(f"{A}/beard-styles/unclassified/{typed['id']}/classify", headers=admin.headers)
    assert r.status_code == 409 and r.json()["error"]["code"] == "already_classified"

    dup = _untyped(db, make_category, make_filter, typed["name"])
    r = client.post(f"{A}/hairstyles/unclassified/{dup}/classify", headers=admin.headers)
    assert r.status_code == 409 and r.json()["error"]["code"] == "duplicate_style"
    assert client.post(f"{A}/hairstyles/unclassified/{uuid.uuid4()}/classify", headers=admin.headers).status_code == 404
    assert client.post(f"{A}/hairstyles/unclassified/{dup}/classify", json={"style": "beard"}, headers=admin.headers).status_code == 422


def test_unclassified_endpoints_are_admin_only(client, customer):
    fid = uuid.uuid4()
    for method, url in (("get", "unclassified"), ("post", f"unclassified/{fid}/classify")):
        for section in ("hairstyles", "beard-styles"):
            assert getattr(client, method)(f"{A}/{section}/{url}").status_code == 401
            assert getattr(client, method)(f"{A}/{section}/{url}", headers=customer.headers).status_code == 403


# ------------------------------------------------------------------ looks built into the Flutter app
def test_built_in_looks_are_counted_and_admin_only(client, admin, customer):
    assert client.get(f"{A}/bundled-filters").status_code == 401
    assert client.get(f"{A}/bundled-filters", headers=customer.headers).status_code == 403
    r = client.get(f"{A}/bundled-filters", headers=admin.headers)
    assert r.status_code == 200
    b = r.json()
    assert b["total"] == len(b["items"]) == b["hair"] + b["beard"] > 0
    assert b["images_2d"] == sum(i["has_2d"] for i in b["items"])
    assert b["moustache"] == sum(i["style"] == "moustache" for i in b["items"])
    assert all(i["style"] is None for i in b["items"] if i["kind"] == "hair")


def test_the_built_in_manifest_matches_the_flutter_source():
    """The manifest is generated from the app's Dart files; this fails when someone adds or removes a bundled filter without
    running scripts/sync_bundled_filters.py. Skipped where the mobile sources are not present (e.g. the backend image)."""
    import importlib.util
    from pathlib import Path

    script = Path(__file__).resolve().parents[1] / "scripts" / "sync_bundled_filters.py"
    spec = importlib.util.spec_from_file_location("sync_bundled_filters", script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    if not module.FILTERS_2D.exists():
        pytest.skip("mobile sources not available")
    assert json.loads(module.OUT.read_text()) == module.build()
