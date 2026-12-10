import uuid

import pytest

FILTERS = "/api/v1/filters"
CATEGORIES = "/api/v1/categories"


@pytest.fixture
def catalog(make_category, make_filter):
    """2 active categories, 1 inactive; mixed filters."""
    cats = {
        "faces": make_category("Faces", sort_order=1),
        "party": make_category("Party", sort_order=2),
        "hidden": make_category("Hidden category", is_active=False, sort_order=3),
    }
    filters = {
        "dog": make_filter(cats["faces"], "Puppy Ears", sort_order=1, description="Cute dog ears"),
        "crown": make_filter(cats["faces"], "Golden Crown", sort_order=2),
        "confetti": make_filter(cats["party"], "Confetti", sort_order=1),
        "draft": make_filter(cats["faces"], "Draft filter", is_active=False),
        "orphaned": make_filter(cats["hidden"], "In hidden category"),
    }
    return {"cats": cats, "filters": filters}


def names(res):
    return [i["name"] for i in res.json()["items"]]


# ------------------------------------------------------------------ filters
def test_lists_only_active_filters_in_active_categories(client, customer, catalog):
    res = client.get(FILTERS, headers=customer.headers)
    assert res.status_code == 200
    body = res.json()
    assert body["total"] == 3
    assert names(res) == ["Puppy Ears", "Golden Crown", "Confetti"]  # category order, then position
    assert (body["page"], body["page_size"]) == (1, 20)


def test_list_items_have_signed_thumbnail_urls_and_no_raw_paths(client, customer, catalog):
    item = client.get(FILTERS, headers=customer.headers).json()["items"][0]
    assert item["thumbnail_url"].startswith("https://signed.test/filter-previews/")
    assert item["category_name"] == "Faces"
    for private_field in ("asset_path", "thumbnail_path", "is_active"):
        assert private_field not in item


def test_pagination(client, customer, catalog):
    first = client.get(FILTERS, params={"page": 1, "page_size": 2}, headers=customer.headers).json()
    second = client.get(FILTERS, params={"page": 2, "page_size": 2}, headers=customer.headers).json()
    assert first["total"] == second["total"] == 3
    assert len(first["items"]) == 2 and len(second["items"]) == 1
    assert {i["id"] for i in first["items"]}.isdisjoint({i["id"] for i in second["items"]})
    assert client.get(FILTERS, params={"page": 9}, headers=customer.headers).json()["items"] == []


def test_filter_by_category(client, customer, catalog):
    res = client.get(FILTERS, params={"category_id": str(catalog["cats"]["party"])}, headers=customer.headers)
    assert names(res) == ["Confetti"]


def test_search(client, customer, catalog):
    assert names(client.get(f"{FILTERS}/search", params={"q": "puppy"}, headers=customer.headers)) == ["Puppy Ears"]
    assert names(client.get(f"{FILTERS}/search", params={"q": "CUTE DOG"}, headers=customer.headers)) == ["Puppy Ears"]  # description
    assert names(client.get(f"{FILTERS}/search", params={"q": "party"}, headers=customer.headers)) == ["Confetti"]  # category name
    assert names(client.get(FILTERS, params={"q": "crown"}, headers=customer.headers)) == ["Golden Crown"]
    # Draft / hidden-category filters never appear in search.
    assert client.get(f"{FILTERS}/search", params={"q": "draft"}, headers=customer.headers).json()["total"] == 0
    assert client.get(f"{FILTERS}/search", params={"q": "hidden"}, headers=customer.headers).json()["total"] == 0


def test_search_treats_wildcards_literally(client, customer, catalog):
    for q in ("%%", "__", "\\\\"):
        assert client.get(f"{FILTERS}/search", params={"q": q}, headers=customer.headers).json()["total"] == 0


def test_filter_details(client, customer, catalog):
    fid = catalog["filters"]["dog"]
    res = client.get(f"{FILTERS}/{fid}", headers=customer.headers)
    assert res.status_code == 200
    assert res.json()["name"] == "Puppy Ears"


@pytest.mark.parametrize("key", ["draft", "orphaned"])
def test_inactive_filters_look_nonexistent(client, customer, catalog, key):
    fid = catalog["filters"][key]
    for suffix in ("", "/preview", "/asset"):
        res = client.get(f"{FILTERS}/{fid}{suffix}", headers=customer.headers)
        assert res.status_code == 404, suffix
        assert res.json()["error"]["code"] == "filter_not_found"


def test_unknown_filter_is_404(client, customer):
    assert client.get(f"{FILTERS}/{uuid.uuid4()}", headers=customer.headers).status_code == 404


def test_preview_information(client, customer, catalog):
    fid = catalog["filters"]["dog"]
    body = client.get(f"{FILTERS}/{fid}/preview", headers=customer.headers).json()
    assert body["filter_id"] == str(fid)
    assert body["thumbnail_url"].startswith("https://signed.test/filter-previews/")
    assert body["preview_url"].startswith("https://signed.test/filter-previews/")
    assert body["expires_in"] == 3600


def test_asset_access_returns_signed_url_and_version(client, customer, catalog):
    fid = catalog["filters"]["dog"]
    body = client.get(f"{FILTERS}/{fid}/asset", headers=customer.headers).json()
    assert body["url"].startswith("https://signed.test/filter-assets/")
    assert str(fid) in body["url"]
    assert body["version"]


def test_list_degrades_but_single_item_endpoints_fail_when_storage_is_down(client, customer, catalog, storage):
    storage.fail = True
    listing = client.get(FILTERS, headers=customer.headers)
    assert listing.status_code == 200
    assert all(i["thumbnail_url"] is None for i in listing.json()["items"])

    res = client.get(f"{FILTERS}/{catalog['filters']['dog']}/asset", headers=customer.headers)
    assert res.status_code == 502
    assert res.json()["error"]["code"] == "storage_error"


# ------------------------------------------------------------------ categories
def test_lists_active_categories_with_active_filter_counts(client, customer, catalog):
    res = client.get(CATEGORIES, headers=customer.headers)
    assert [(c["name"], c["filter_count"]) for c in res.json()["items"]] == [("Faces", 2), ("Party", 1)]


def test_category_details_and_filters(client, customer, catalog):
    cid = catalog["cats"]["faces"]
    assert client.get(f"{CATEGORIES}/{cid}", headers=customer.headers).json()["name"] == "Faces"
    res = client.get(f"{CATEGORIES}/{cid}/filters", headers=customer.headers)
    assert names(res) == ["Puppy Ears", "Golden Crown"]


def test_inactive_or_unknown_category_is_404(client, customer, catalog):
    for cid in (catalog["cats"]["hidden"], uuid.uuid4()):
        for suffix in ("", "/filters"):
            res = client.get(f"{CATEGORIES}/{cid}{suffix}", headers=customer.headers)
            assert res.status_code == 404
            assert res.json()["error"]["code"] == "category_not_found"


# ------------------------------------------------------------------ access control & validation
@pytest.mark.parametrize(
    "path",
    [FILTERS, f"{FILTERS}/search?q=ab", f"{FILTERS}/{uuid.uuid4()}", f"{FILTERS}/{uuid.uuid4()}/asset",
     f"{FILTERS}/{uuid.uuid4()}/preview", CATEGORIES, f"{CATEGORIES}/{uuid.uuid4()}", f"{CATEGORIES}/{uuid.uuid4()}/filters"],
)
def test_catalog_requires_authentication(client, path):
    assert client.get(path).status_code == 401


@pytest.mark.parametrize(
    "path",
    [f"{FILTERS}?page=0", f"{FILTERS}?page_size=0", f"{FILTERS}?page_size=101", f"{FILTERS}?category_id=nope",
     f"{FILTERS}/search", f"{FILTERS}/search?q=a", f"{FILTERS}/not-a-uuid", f"{CATEGORIES}/not-a-uuid"],
)
def test_catalog_input_validation(client, customer, path):
    res = client.get(path, headers=customer.headers)
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "validation_error"
