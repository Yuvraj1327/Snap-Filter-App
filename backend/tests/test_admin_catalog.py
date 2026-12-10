import uuid

A = "/api/v1/admin"


# ------------------------------------------------------------------ categories
def test_category_lifecycle(client, admin):
    created = client.post(f"{A}/categories", json={"name": "Animals", "sort_order": 2}, headers=admin.headers)
    assert created.status_code == 201
    cid = created.json()["id"]
    assert created.json()["is_active"] is True
    assert created.json()["filter_count"] == 0

    patched = client.patch(f"{A}/categories/{cid}", json={"description": "Furry friends"}, headers=admin.headers)
    assert patched.json()["description"] == "Furry friends"
    assert patched.json()["name"] == "Animals"

    assert client.post(f"{A}/categories/{cid}/disable", headers=admin.headers).json()["is_active"] is False
    assert client.post(f"{A}/categories/{cid}/enable", headers=admin.headers).json()["is_active"] is True

    assert client.get(f"{A}/categories", headers=admin.headers).json()["total"] == 1
    assert client.delete(f"{A}/categories/{cid}", headers=admin.headers).status_code == 204
    assert client.get(f"{A}/categories/{cid}", headers=admin.headers).status_code == 404


def test_category_names_are_unique_case_insensitively(client, admin):
    client.post(f"{A}/categories", json={"name": "Animals"}, headers=admin.headers)
    res = client.post(f"{A}/categories", json={"name": "ANIMALS"}, headers=admin.headers)
    assert res.status_code == 409
    assert res.json()["error"]["code"] == "category_name_taken"

    other = client.post(f"{A}/categories", json={"name": "Other"}, headers=admin.headers).json()["id"]
    assert client.patch(f"{A}/categories/{other}", json={"name": "animals"}, headers=admin.headers).status_code == 409
    # Renaming to its own name (different case) is fine.
    assert client.patch(f"{A}/categories/{other}", json={"name": "OTHER"}, headers=admin.headers).status_code == 200


def test_category_with_filters_cannot_be_deleted(client, admin, make_category, make_filter):
    cid = make_category("Busy")
    make_filter(cid, is_active=False)
    res = client.delete(f"{A}/categories/{cid}", headers=admin.headers)
    assert res.status_code == 409
    assert res.json()["error"]["code"] == "category_not_empty"


def test_admin_category_list_includes_inactive_and_counts_all_filters(client, admin, make_category, make_filter):
    cid = make_category("Mixed", is_active=False)
    make_filter(cid, is_active=True)
    make_filter(cid, is_active=False)
    body = client.get(f"{A}/categories", headers=admin.headers).json()
    assert body["items"][0]["filter_count"] == 2
    assert client.get(f"{A}/categories", params={"is_active": "true"}, headers=admin.headers).json()["total"] == 0


def test_category_validation(client, admin):
    for payload in ({}, {"name": ""}, {"name": "x" * 101}, {"name": "ok", "is_active": False}):
        assert client.post(f"{A}/categories", json=payload, headers=admin.headers).status_code == 422, payload
    assert client.patch(f"{A}/categories/{uuid.uuid4()}", json={"name": "x"}, headers=admin.headers).status_code == 404


# ------------------------------------------------------------------ filters
def new_filter(client, admin, category_id, name="Rainbow"):
    res = client.post(f"{A}/filters", json={"category_id": str(category_id), "name": name}, headers=admin.headers)
    assert res.status_code == 201, res.text
    return res.json()


def test_new_filters_start_inactive_and_cannot_be_enabled_without_assets(client, admin, make_category):
    f = new_filter(client, admin, make_category())
    assert f["is_active"] is False
    assert f["asset_path"] is None

    res = client.post(f"{A}/filters/{f['id']}/enable", headers=admin.headers)
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "filter_not_ready"


def test_full_filter_workflow_upload_attach_enable_disable(client, admin, customer, make_category, storage):
    cid = make_category("Faces")
    f = new_filter(client, admin, cid)
    fid = f["id"]

    # 1) signed upload URLs (the file goes straight to storage, not through this API)
    asset = client.post(f"{A}/filters/{fid}/uploads", json={"kind": "asset", "filename": "lens.zip"}, headers=admin.headers).json()
    thumb = client.post(f"{A}/filters/{fid}/uploads", json={"kind": "thumbnail", "filename": "t.png"}, headers=admin.headers).json()
    assert asset["bucket"] == "filter-assets" and thumb["bucket"] == "filter-previews"
    assert asset["path"].startswith(f"{fid}/asset-") and asset["path"].endswith("-lens.zip")
    assert asset["upload_url"].startswith("https://upload.test/") and asset["token"] == "up"

    # 2) cannot reference a file that was never uploaded
    res = client.patch(f"{A}/filters/{fid}", json={"asset_path": asset["path"]}, headers=admin.headers)
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "asset_not_uploaded"

    # 3) after the upload, attach the paths
    storage.objects.update({(asset["bucket"], asset["path"]), (thumb["bucket"], thumb["path"])})
    patched = client.patch(
        f"{A}/filters/{fid}",
        json={"asset_path": asset["path"], "thumbnail_path": thumb["path"], "name": "Rainbow v2"},
        headers=admin.headers,
    )
    assert patched.status_code == 200
    assert patched.json()["name"] == "Rainbow v2"
    assert patched.json()["thumbnail_url"].startswith("https://signed.test/filter-previews/")

    # 4) still hidden from customers until enabled
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0
    enabled = client.post(f"{A}/filters/{fid}/enable", headers=admin.headers)
    assert enabled.status_code == 200 and enabled.json()["is_active"] is True
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 1

    # 5) disabling hides it again
    assert client.post(f"{A}/filters/{fid}/disable", headers=admin.headers).json()["is_active"] is False
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0
    assert client.get(f"/api/v1/filters/{fid}", headers=customer.headers).status_code == 404


def test_asset_path_must_belong_to_the_filter(client, admin, make_category, storage):
    f = new_filter(client, admin, make_category())
    other = uuid.uuid4()
    for bad in (f"{other}/asset-x.bin", "asset-x.bin", f"{f['id']}/../{other}/x.bin", f"{f['id']}/a b.bin", f"{f['id']}/"):
        res = client.patch(f"{A}/filters/{f['id']}", json={"asset_path": bad}, headers=admin.headers)
        assert res.status_code == 422, bad
        assert res.json()["error"]["code"] == "invalid_asset_path", bad


def test_active_filter_keeps_its_assets_and_replaced_files_are_removed(client, admin, make_category, make_filter, storage):
    fid = make_filter(make_category(), "Live filter")
    old_thumb = f"{fid}/thumbnail-thumb.png"

    res = client.patch(f"{A}/filters/{fid}", json={"asset_path": None}, headers=admin.headers)
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "filter_not_ready"

    new_thumb = f"{fid}/thumbnail-new.png"
    storage.objects.add(("filter-previews", new_thumb))
    res = client.patch(f"{A}/filters/{fid}", json={"thumbnail_path": new_thumb}, headers=admin.headers)
    assert res.status_code == 200
    assert ("filter-previews", old_thumb) in storage.removed


def test_changing_category_requires_an_existing_category(client, admin, make_category):
    f = new_filter(client, admin, make_category("One"))
    target = make_category("Two")
    assert client.patch(f"{A}/filters/{f['id']}", json={"category_id": str(target)}, headers=admin.headers).json()["category_name"] == "Two"
    res = client.patch(f"{A}/filters/{f['id']}", json={"category_id": str(uuid.uuid4())}, headers=admin.headers)
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "category_not_found"
    res = client.post(f"{A}/filters", json={"category_id": str(uuid.uuid4()), "name": "x"}, headers=admin.headers)
    assert res.status_code == 422


def test_delete_filter_removes_row_and_stored_files(client, admin, make_category, make_filter, storage, db):
    fid = make_filter(make_category())
    assert client.delete(f"{A}/filters/{fid}", headers=admin.headers).status_code == 204
    assert db.execute("select count(*) as n from public.filters where id = %s", [fid]).fetchone()["n"] == 0
    assert {p for _, p in storage.removed} == {
        f"{fid}/asset-lens.bin", f"{fid}/thumbnail-thumb.png", f"{fid}/preview-large.png"
    }
    assert client.delete(f"{A}/filters/{fid}", headers=admin.headers).status_code == 404


def test_delete_succeeds_even_if_storage_cleanup_fails(client, admin, make_category, make_filter, storage, db):
    fid = make_filter(make_category())
    storage.fail = True
    assert client.delete(f"{A}/filters/{fid}", headers=admin.headers).status_code == 204
    assert db.execute("select count(*) as n from public.filters where id = %s", [fid]).fetchone()["n"] == 0


def test_admin_filter_list_shows_every_status_and_supports_filters(client, admin, make_category, make_filter):
    cat = make_category()
    make_filter(cat, "Live one")
    make_filter(cat, "Draft one", is_active=False)
    body = client.get(f"{A}/filters", headers=admin.headers).json()
    assert body["total"] == 2
    assert {"asset_path", "thumbnail_path", "is_active"} <= set(body["items"][0])
    assert client.get(f"{A}/filters", params={"is_active": "false"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/filters", params={"q": "draft"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/filters", params={"category_id": str(uuid.uuid4())}, headers=admin.headers).json()["total"] == 0


def test_filter_input_validation(client, admin, make_category):
    cid = str(make_category())
    for payload in ({}, {"category_id": cid}, {"category_id": cid, "name": ""}, {"category_id": "x", "name": "n"},
                    {"category_id": cid, "name": "n", "is_active": True}):
        assert client.post(f"{A}/filters", json=payload, headers=admin.headers).status_code == 422, payload
    f = new_filter(client, admin, cid)
    # availability can only change through enable/disable
    assert client.patch(f"{A}/filters/{f['id']}", json={"is_active": True}, headers=admin.headers).status_code == 422
    for body in ({"kind": "video", "filename": "a"}, {"kind": "asset", "filename": ""}, {"kind": "asset"}):
        assert client.post(f"{A}/filters/{f['id']}/uploads", json=body, headers=admin.headers).status_code == 422
    assert client.post(f"{A}/filters/{f['id']}/uploads", json={"kind": "asset", "filename": "..."}, headers=admin.headers).status_code == 422
    assert client.get(f"{A}/filters/{uuid.uuid4()}", headers=admin.headers).status_code == 404
    assert client.post(f"{A}/filters/{uuid.uuid4()}/uploads", json={"kind": "asset", "filename": "a.bin"}, headers=admin.headers).status_code == 404


def test_upload_file_names_are_sanitised(client, admin, make_category):
    f = new_filter(client, admin, make_category())
    res = client.post(
        f"{A}/filters/{f['id']}/uploads", json={"kind": "asset", "filename": "../../etc/pa ss wd?.bin"}, headers=admin.headers
    )
    assert res.status_code == 200
    path = res.json()["path"]
    assert path.count("/") == 1 and path.startswith(f"{f['id']}/asset-")
    assert " " not in path and ".." not in path and "?" not in path
