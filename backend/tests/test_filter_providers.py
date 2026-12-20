"""Unified catalogue: 2D filters, Snapchat Lenses and published 3D Lenses in one customer list, with drafts hidden."""

import pytest

A = "/api/v1/admin"
LENS = {"provider": "snap_lens", "lens_id": "lens-1", "lens_group_id": "group-1"}


def create(client, admin, category, name="Lens", **extra):
    return client.post(f"{A}/filters", json={"category_id": str(category), "name": name, **extra}, headers=admin.headers)


def test_existing_filters_are_2d_without_lens_ids(client, admin, customer, make_category, make_filter):
    cat = make_category("Hair")
    fid = make_filter(cat, "Old", is_active=True)
    item = client.get("/api/v1/filters", headers=customer.headers).json()["items"][0]
    assert item["provider"] == "overlay_2d" and item["lens_id"] is None and item["lens_group_id"] is None
    assert client.get(f"{A}/filters/{fid}", headers=admin.headers).json()["provider"] == "overlay_2d"


def test_snap_lens_filter_is_listed_with_its_lens_and_group_once_published(client, admin, customer, make_category):
    cat = make_category("Snap")
    made = create(client, admin, cat, "Cutout", **LENS)
    assert made.status_code == 201, made.text
    fid = made.json()["id"]
    assert made.json()["is_active"] is False  # drafts are never created live
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0
    res = client.post(f"{A}/filters/{fid}/enable", headers=admin.headers)  # a Lens needs no picture
    assert res.status_code == 200, res.text
    item = client.get("/api/v1/filters", headers=customer.headers).json()["items"][0]
    assert (item["provider"], item["lens_id"], item["lens_group_id"]) == ("snap_lens", "lens-1", "group-1")
    assert client.get(f"/api/v1/filters/{fid}/asset", headers=customer.headers).status_code == 404  # no raw asset to fetch


def test_3d_model_without_a_published_lens_stays_hidden(client, admin, customer, make_category):
    cat = make_category("Hair")
    made = create(client, admin, cat, "Classic Short 3D", provider="model_3d").json()
    refused = client.post(f"{A}/filters/{made['id']}/enable", headers=admin.headers)
    assert refused.status_code == 422 and refused.json()["error"]["code"] == "lens_not_set"
    assert client.get("/api/v1/filters", headers=customer.headers).json()["total"] == 0
    # once its Lens is published and registered it goes live as a 3D filter that runs on Camera Kit
    patched = client.patch(f"{A}/filters/{made['id']}", json={"lens_id": "l3d", "lens_group_id": "g3d"}, headers=admin.headers)
    assert patched.status_code == 200
    assert client.post(f"{A}/filters/{made['id']}/enable", headers=admin.headers).status_code == 200
    item = client.get("/api/v1/filters", headers=customer.headers).json()["items"][0]
    assert item["provider"] == "model_3d" and item["lens_id"] == "l3d"


@pytest.mark.parametrize(
    "extra",
    [
        {"provider": "snap_lens", "lens_id": "only-one"},  # id without group
        {"lens_id": "x", "lens_group_id": "y"},  # 2D filter with a Lens
        {"provider": "snap_lens", "lens_id": "bad id", "lens_group_id": "g"},  # spaces
        {"provider": "snap_lens", "lens_id": "a/b", "lens_group_id": "g"},
        {"provider": "hologram"},
    ],
)
def test_invalid_provider_or_lens_fields_are_rejected(client, admin, make_category, extra):
    assert create(client, admin, make_category("C"), **extra).status_code == 422


def test_provider_changes_are_validated_against_the_current_row(client, admin, make_category):
    cat = make_category("C")
    fid = create(client, admin, cat, "L", **LENS).json()["id"]
    client.post(f"{A}/filters/{fid}/enable", headers=admin.headers)
    res = client.patch(f"{A}/filters/{fid}", json={"lens_id": None, "lens_group_id": None}, headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "filter_not_ready"  # live Lens must keep its ids
    res = client.patch(f"{A}/filters/{fid}", json={"provider": "overlay_2d"}, headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "invalid_lens"  # a 2D filter has no Lens


def test_database_refuses_a_live_lens_filter_without_ids(db, make_category):
    cat = make_category("C")
    with pytest.raises(Exception, match="filters_live_lens_needs_ids"):
        db.execute(
            "insert into public.filters (category_id, name, provider, is_active) values (%s, 'x', 'snap_lens', true)", [cat]
        )


def test_2d_filters_still_need_their_picture_to_be_enabled(client, admin, make_category):
    fid = create(client, admin, make_category("C"), "Plain").json()["id"]
    res = client.post(f"{A}/filters/{fid}/enable", headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "filter_not_ready"


def test_provider_migration_rolls_back_cleanly_and_can_be_reapplied(db, make_category, make_filter):
    """The rollback script removes the columns, restores the old 2D-only rule and keeps existing data."""
    from tests.conftest import MIGRATIONS, ROOT

    up = next(m for m in MIGRATIONS if m.name == "20261221100000_filter_provider.sql").read_text()
    down = (ROOT / "supabase" / "rollback" / "20261221100000_filter_provider_down.sql").read_text()
    fid = make_filter(make_category("Hair"), "Old", is_active=True)
    db.execute(
        "insert into public.filters (category_id, name, provider, lens_id, lens_group_id, is_active) "
        "select category_id, 'A lens', 'snap_lens', 'l', 'g', true from public.filters where id = %s",
        [fid],
    )
    try:
        db.execute(down)
        cols = {r["column_name"] for r in db.execute(
            "select column_name from information_schema.columns where table_name = 'filters' and table_schema = 'public'"
        ).fetchall()}
        assert not {"provider", "lens_id", "lens_group_id"} & cols
        rows = db.execute("select name, is_active from public.filters order by name").fetchall()
        assert [(r["name"], r["is_active"]) for r in rows] == [("A lens", False), ("Old", True)]  # lens filter switched off
        with pytest.raises(Exception, match="filters_active_requires_assets"):  # the original rule is back
            db.execute("update public.filters set is_active = true where name = 'A lens'")
    finally:
        db.execute(up)
    assert db.execute("select provider from public.filters where name = 'Old'").fetchone()["provider"] == "overlay_2d"
