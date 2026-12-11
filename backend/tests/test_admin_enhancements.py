"""Admin enhancements: app settings, languages, featured filters, feedback, referrals,
admin account, dashboard insights, filter analytics and trending."""

import uuid

A = "/api/v1/admin"


def code(response):
    return response.json()["error"]["code"]


# ------------------------------------------------------------------ app settings
def test_settings_start_with_defaults_and_can_be_updated(client, admin):
    body = client.get(f"{A}/app-settings", headers=admin.headers).json()
    assert body["app_name"] == "Snap Filter" and body["maintenance_mode"] is False
    assert body["logo_url"] is None and body["support_email"] is None

    res = client.patch(
        f"{A}/app-settings",
        json={
            "app_name": "  Snap Pro ",
            "support_email": "help@example.test",
            "website_url": "https://example.test",
            "terms_url": "https://example.test/terms",
            "min_supported_version_android": "1.2.0",
            "latest_version_android": "1.4.0",
        },
        headers=admin.headers,
    )
    assert res.status_code == 200, res.text
    out = res.json()
    assert out["app_name"] == "Snap Pro" and out["support_email"] == "help@example.test"
    assert out["updated_by"] == str(admin.id)
    # persisted
    assert client.get(f"{A}/app-settings", headers=admin.headers).json()["latest_version_android"] == "1.4.0"

    # a blank string clears an optional field; omitted fields are untouched
    cleared = client.patch(f"{A}/app-settings", json={"website_url": "  "}, headers=admin.headers).json()
    assert cleared["website_url"] is None and cleared["terms_url"] == "https://example.test/terms"


def test_settings_validation(client, admin):
    def patch(payload):
        return client.patch(f"{A}/app-settings", json=payload, headers=admin.headers)

    assert patch({"support_email": "not-an-email"}).status_code == 422
    assert patch({"website_url": "ftp://example.test"}).status_code == 422
    assert patch({"website_url": "javascript:alert(1)"}).status_code == 422
    assert patch({"latest_version_ios": "1.2"}).status_code == 422
    assert patch({"app_name": "   "}).status_code == 422
    assert patch({"unknown_field": 1}).status_code == 422
    assert patch({"maintenance_message": "x" * 501}).status_code == 422
    # min above latest, in one request
    assert patch({"min_supported_version_ios": "2.0.0", "latest_version_ios": "1.0.0"}).status_code == 422
    # ... and against the stored value
    assert patch({"latest_version_ios": "2.0.0"}).status_code == 200
    res = patch({"min_supported_version_ios": "3.0.0"})
    assert res.status_code == 422 and code(res) == "invalid_version_range"
    # forcing an update needs a latest version; ios has one now
    assert patch({"force_update": True}).status_code == 200


def test_force_update_requires_a_latest_version(client, admin):
    res = client.patch(f"{A}/app-settings", json={"force_update": True}, headers=admin.headers)
    assert res.status_code == 422 and code(res) == "force_update_needs_version"
    assert client.get(f"{A}/app-settings", headers=admin.headers).json()["force_update"] is False


def test_logo_upload_flow(client, admin, storage):
    signed = client.post(f"{A}/app-settings/logo-upload", json={"filename": "My Logo.png"}, headers=admin.headers)
    assert signed.status_code == 200
    path = signed.json()["path"]
    assert signed.json()["bucket"] == "app-branding" and path.endswith("My_Logo.png")

    # not uploaded yet -> refused
    res = client.patch(f"{A}/app-settings", json={"logo_path": path}, headers=admin.headers)
    assert res.status_code == 422 and code(res) == "asset_not_uploaded"

    storage.objects.add(("app-branding", path))
    out = client.patch(f"{A}/app-settings", json={"logo_path": path}, headers=admin.headers).json()
    assert out["logo_path"] == path and out["logo_url"].startswith("https://signed.test/app-branding/")

    # replacing removes the old file
    second = client.post(f"{A}/app-settings/logo-upload", json={"filename": "new.png"}, headers=admin.headers).json()["path"]
    storage.objects.add(("app-branding", second))
    client.patch(f"{A}/app-settings", json={"logo_path": second}, headers=admin.headers)
    assert ("app-branding", path) in storage.removed

    # clearing
    assert client.patch(f"{A}/app-settings", json={"logo_path": None}, headers=admin.headers).json()["logo_path"] is None
    # unsafe path
    assert client.patch(f"{A}/app-settings", json={"logo_path": "../x"}, headers=admin.headers).status_code == 422


def test_settings_page_still_loads_when_storage_is_down(client, admin, storage):
    path = client.post(f"{A}/app-settings/logo-upload", json={"filename": "a.png"}, headers=admin.headers).json()["path"]
    storage.objects.add(("app-branding", path))
    client.patch(f"{A}/app-settings", json={"logo_path": path}, headers=admin.headers)
    storage.fail = True
    res = client.get(f"{A}/app-settings", headers=admin.headers)
    assert res.status_code == 200 and res.json()["logo_url"] is None


def test_public_config_needs_no_login_and_reflects_settings(client, admin):
    anonymous = client.get("/api/v1/app/config")
    assert anonymous.status_code == 200
    cfg = anonymous.json()
    assert cfg["maintenance"] == {"enabled": False, "message": None}
    assert [lang["code"] for lang in cfg["languages"]] == ["en"]
    assert "updated_by" not in cfg and "logo_path" not in cfg  # admin-only fields stay private

    client.patch(
        f"{A}/app-settings",
        json={"maintenance_mode": True, "maintenance_message": "Back soon", "latest_version_android": "2.0.0",
              "min_supported_version_android": "1.5.0", "force_update": True,
              "store_url_android": "https://play.example.test/app", "privacy_url": "https://example.test/privacy"},
        headers=admin.headers,
    )
    cfg = client.get("/api/v1/app/config").json()
    assert cfg["maintenance"] == {"enabled": True, "message": "Back soon"}
    assert cfg["force_update"] is True
    assert cfg["android"] == {"min_supported": "1.5.0", "latest": "2.0.0", "store_url": "https://play.example.test/app"}
    assert cfg["ios"]["latest"] is None
    assert cfg["links"]["privacy"] == "https://example.test/privacy"


# ------------------------------------------------------------------ languages
def test_languages_lifecycle(client, admin, make_user, db):
    langs = client.get(f"{A}/languages", headers=admin.headers).json()
    assert [(x["code"], x["is_default"]) for x in langs] == [("en", True)]

    hi = client.post(f"{A}/languages", json={"code": "hi", "name": "Hindi", "native_name": "हिन्दी"}, headers=admin.headers)
    assert hi.status_code == 201 and hi.json()["is_default"] is False
    assert client.post(f"{A}/languages", json={"code": "hi", "name": "Hindi"}, headers=admin.headers).status_code == 409
    assert client.post(f"{A}/languages", json={"code": "HI!", "name": "Bad"}, headers=admin.headers).status_code == 422

    # users count comes from real profiles
    u = make_user("hindi@example.test")
    db.execute("update public.profiles set language_code = 'hi' where id = %s", [u.id])
    hindi = next(x for x in client.get(f"{A}/languages", headers=admin.headers).json() if x["code"] == "hi")
    assert hindi["users"] == 1

    # the default cannot be disabled or deleted
    assert code(client.patch(f"{A}/languages/en", json={"is_active": False}, headers=admin.headers)) == "language_is_default"
    assert code(client.delete(f"{A}/languages/en", headers=admin.headers)) == "language_is_default"

    # a disabled language cannot become the default and is hidden from the public config
    client.patch(f"{A}/languages/hi", json={"is_active": False}, headers=admin.headers)
    assert code(client.post(f"{A}/languages/hi/default", headers=admin.headers)) == "language_inactive"
    assert [x["code"] for x in client.get("/api/v1/app/config").json()["languages"]] == ["en"]

    client.patch(f"{A}/languages/hi", json={"is_active": True, "name": "Hindi (India)"}, headers=admin.headers)
    switched = client.post(f"{A}/languages/hi/default", headers=admin.headers).json()
    assert switched["is_default"] is True
    after = {x["code"]: x["is_default"] for x in client.get(f"{A}/languages", headers=admin.headers).json()}
    assert after == {"en": False, "hi": True}

    assert client.delete(f"{A}/languages/en", headers=admin.headers).status_code == 204
    assert client.delete(f"{A}/languages/en", headers=admin.headers).status_code == 404
    assert client.patch(f"{A}/languages/zz", json={"name": "x"}, headers=admin.headers).status_code == 404


# ------------------------------------------------------------------ featured filters
def test_featured_filters(client, admin, customer, make_category, make_filter):
    cat = make_category("Fun")
    a = make_filter(cat, "Alpha", is_active=True)
    b = make_filter(cat, "Beta", is_active=True)
    draft = make_filter(cat, "Draft", is_active=False)

    assert client.get(f"{A}/featured-filters", headers=admin.headers).json() == []
    assert client.put(f"{A}/featured-filters/{b}", json={"featured_order": 1}, headers=admin.headers).status_code == 200
    out = client.put(f"{A}/featured-filters/{a}", json={"featured_order": 0}, headers=admin.headers).json()
    assert out["is_featured"] is True and out["featured_order"] == 0

    res = client.put(f"{A}/featured-filters/{draft}", json={"featured_order": 0}, headers=admin.headers)
    assert res.status_code == 422 and code(res) == "filter_not_active"
    assert client.put(f"{A}/featured-filters/{uuid.uuid4()}", json={}, headers=admin.headers).status_code == 404
    assert client.put(f"{A}/featured-filters/{a}", json={"featured_order": -1}, headers=admin.headers).status_code == 422

    featured = client.get(f"{A}/featured-filters", headers=admin.headers).json()
    assert [f["name"] for f in featured] == ["Alpha", "Beta"]
    assert featured[0]["thumbnail_url"].startswith("https://signed.test/")

    # re-ordering keeps it featured
    client.put(f"{A}/featured-filters/{a}", json={"featured_order": 5}, headers=admin.headers)
    assert [f["name"] for f in client.get(f"{A}/featured-filters", headers=admin.headers).json()] == ["Beta", "Alpha"]

    # the customer app only sees active featured filters
    names = [f["name"] for f in client.get("/api/v1/filters/featured", headers=customer.headers).json()]
    assert names == ["Beta", "Alpha"]
    client.post(f"{A}/filters/{b}/disable", headers=admin.headers)
    assert [f["name"] for f in client.get("/api/v1/filters/featured", headers=customer.headers).json()] == ["Alpha"]
    assert client.get("/api/v1/filters/featured").status_code == 401

    # filters list can be narrowed to featured
    listed = client.get(f"{A}/filters", params={"is_featured": "true"}, headers=admin.headers).json()
    assert {f["name"] for f in listed["items"]} == {"Alpha", "Beta"}

    gone = client.delete(f"{A}/featured-filters/{a}", headers=admin.headers).json()
    assert gone["is_featured"] is False
    assert client.get("/api/v1/filters/featured", headers=customer.headers).json() == []


def test_missing_files_filter(client, admin, make_category, make_filter):
    cat = make_category()
    make_filter(cat, "Complete", is_active=True)
    make_filter(cat, "Empty", is_active=False)
    items = client.get(f"{A}/filters", params={"missing_files": "true"}, headers=admin.headers).json()["items"]
    assert [f["name"] for f in items] == ["Empty"]


# ------------------------------------------------------------------ feedback
def test_feedback_submission_and_management(client, admin, customer, other_customer):
    assert client.post("/api/v1/feedback", json={"message": "hi"}).status_code == 401
    assert client.post("/api/v1/feedback", json={"message": "   "}, headers=customer.headers).status_code == 422
    assert client.post("/api/v1/feedback", json={"message": "x", "type": "spam"}, headers=customer.headers).status_code == 422
    assert client.post("/api/v1/feedback", json={"message": "x", "status": "resolved"}, headers=customer.headers).status_code == 422

    sent = client.post(
        "/api/v1/feedback",
        json={"type": "bug", "subject": "Crash", "message": "App crashes on launch", "platform": "ios", "app_version": "1.0.0"},
        headers=customer.headers,
    )
    assert sent.status_code == 201 and sent.json()["status"] == "open"
    fid = sent.json()["id"]
    client.post("/api/v1/feedback", json={"message": "Love it", "type": "feedback"}, headers=other_customer.headers)

    # customers cannot read the admin side
    assert client.get(f"{A}/feedback", headers=customer.headers).status_code == 403

    summary = client.get(f"{A}/feedback/summary", headers=admin.headers).json()
    assert summary == {"total": 2, "open": 2, "in_progress": 0, "resolved": 0, "closed": 0}

    listing = client.get(f"{A}/feedback", headers=admin.headers).json()
    assert listing["total"] == 2
    item = next(i for i in listing["items"] if i["id"] == fid)
    assert item["user_email"] == customer.email and item["platform"] == "ios" and item["user_name"] == "Casey Customer"

    assert client.get(f"{A}/feedback", params={"type": "bug"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/feedback", params={"q": "crashes"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/feedback", params={"q": "other@example"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/feedback", params={"q": "%"}, headers=admin.headers).json()["total"] == 0
    assert client.get(f"{A}/feedback", params={"status": "bogus"}, headers=admin.headers).status_code == 422

    prog = client.patch(f"{A}/feedback/{fid}", json={"status": "in_progress", "admin_note": " Looking "}, headers=admin.headers).json()
    assert prog["status"] == "in_progress" and prog["admin_note"] == "Looking" and prog["resolved_at"] is None
    done = client.patch(f"{A}/feedback/{fid}", json={"status": "resolved"}, headers=admin.headers).json()
    assert done["resolved_at"] is not None and done["admin_note"] == "Looking"
    reopened = client.patch(f"{A}/feedback/{fid}", json={"status": "open"}, headers=admin.headers).json()
    assert reopened["resolved_at"] is None
    assert client.patch(f"{A}/feedback/{fid}", json={"admin_note": ""}, headers=admin.headers).json()["admin_note"] is None
    assert client.patch(f"{A}/feedback/{fid}", json={"status": "nope"}, headers=admin.headers).status_code == 422

    assert client.delete(f"{A}/feedback/{fid}", headers=admin.headers).status_code == 204
    assert client.get(f"{A}/feedback/{fid}", headers=admin.headers).status_code == 404
    assert client.get(f"{A}/feedback/summary", headers=admin.headers).json()["total"] == 1


def test_feedback_is_throttled_per_user(client, customer, other_customer):
    from app.services.feedback import MAX_FEEDBACK_PER_HOUR

    for i in range(MAX_FEEDBACK_PER_HOUR):
        assert client.post("/api/v1/feedback", json={"message": f"m{i}"}, headers=customer.headers).status_code == 201
    blocked = client.post("/api/v1/feedback", json={"message": "one too many"}, headers=customer.headers)
    assert blocked.status_code == 429 and code(blocked) == "feedback_rate_limited"
    # another customer is unaffected
    assert client.post("/api/v1/feedback", json={"message": "fine"}, headers=other_customer.headers).status_code == 201


def test_feedback_survives_user_deletion(client, admin, customer, db):
    client.post("/api/v1/feedback", json={"message": "Remember me"}, headers=customer.headers)
    db.execute("delete from auth.users where id = %s", [customer.id])
    item = client.get(f"{A}/feedback", headers=admin.headers).json()["items"][0]
    assert item["user_id"] is None and item["user_email"] == customer.email  # captured address kept


# ------------------------------------------------------------------ referrals
def _refer(db, referrer, referred):
    db.execute(
        "insert into public.referrals (referrer_id, referred_id, referral_code_used) "
        "select %s, %s, referral_code from public.profiles where id = %s",
        [referrer.id, referred.id, referrer.id],
    )


def test_referral_management(client, admin, customer, other_customer, make_user, db):
    empty = client.get(f"{A}/referrals/summary", headers=admin.headers).json()
    assert empty["total"] == 0 and empty["top_referrers"] == [] and empty["series"] == []
    assert client.get(f"{A}/referrals", headers=admin.headers).json()["total"] == 0

    third = make_user("third@example.test")
    _refer(db, customer, other_customer)
    _refer(db, customer, third)
    db.execute("update public.referrals set created_at = now() - interval '40 days' where referred_id = %s", [third.id])

    summary = client.get(f"{A}/referrals/summary", headers=admin.headers).json()
    assert (summary["total"], summary["last_7_days"], summary["last_30_days"], summary["unique_referrers"]) == (2, 1, 1, 1)
    assert summary["top_referrers"][0]["email"] == customer.email and summary["top_referrers"][0]["referrals"] == 2
    assert summary["referred_share_of_users"] == round(2 / 4, 4)
    assert sum(p["count"] for p in summary["series"]) == 1

    listing = client.get(f"{A}/referrals", headers=admin.headers).json()
    assert listing["total"] == 2
    row = next(r for r in listing["items"] if r["referred_id"] == str(other_customer.id))
    assert row["referrer_email"] == customer.email and row["referred_name"] == "Olivia Other"
    assert client.get(f"{A}/referrals", params={"q": "third@"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/referrals", params={"referrer_id": str(other_customer.id)}, headers=admin.headers).json()["total"] == 0

    assert client.delete(f"{A}/referrals/{row['id']}", headers=admin.headers).status_code == 204
    assert client.delete(f"{A}/referrals/{row['id']}", headers=admin.headers).status_code == 404
    assert client.get(f"{A}/referrals/summary", headers=admin.headers).json()["total"] == 1
    # revoking lets the user apply a code again
    code_ = client.get("/api/v1/referrals/me", headers=customer.headers).json()["referral_code"]
    assert client.post("/api/v1/referrals/apply", json={"code": code_}, headers=other_customer.headers).status_code == 201


# ------------------------------------------------------------------ admin account
def test_admin_profile_and_avatar(client, admin, storage):
    me = client.get(f"{A}/me/profile", headers=admin.headers).json()
    assert me["email"] == admin.email and me["full_name"] == "Ada Admin" and me["avatar_url"] is None

    assert client.patch(f"{A}/me/profile", json={"full_name": " Ada L. "}, headers=admin.headers).json()["full_name"] == "Ada L."
    assert client.patch(f"{A}/me/profile", json={"full_name": ""}, headers=admin.headers).status_code == 422
    assert client.patch(f"{A}/me/profile", json={"email": "x@y.zz"}, headers=admin.headers).status_code == 422
    assert client.patch(f"{A}/me/profile", json={"role": "admin"}, headers=admin.headers).status_code == 422

    signed = client.post(f"{A}/me/avatar-upload", json={"filename": "me.png"}, headers=admin.headers).json()
    path = signed["path"]
    assert path.startswith(f"{admin.id}/") and signed["bucket"] == "admin-avatars"
    assert client.patch(f"{A}/me/profile", json={"avatar_path": path}, headers=admin.headers).status_code == 422  # not uploaded
    storage.objects.add(("admin-avatars", path))
    out = client.patch(f"{A}/me/profile", json={"avatar_path": path}, headers=admin.headers).json()
    assert out["avatar_url"].startswith("https://signed.test/admin-avatars/")

    # someone else's folder is refused, even if a file exists there
    other = f"{uuid.uuid4()}/avatar-1-x.png"
    storage.objects.add(("admin-avatars", other))
    res = client.patch(f"{A}/me/profile", json={"avatar_path": other}, headers=admin.headers)
    assert res.status_code == 422 and code(res) == "invalid_asset_path"

    assert client.patch(f"{A}/me/profile", json={"avatar_path": None}, headers=admin.headers).json()["avatar_path"] is None
    assert ("admin-avatars", path) in storage.removed


def test_account_endpoints_are_per_admin(client, admin, make_user):
    second = make_user("second-admin@example.test", role="admin", full_name="Second")
    client.patch(f"{A}/me/profile", json={"full_name": "Changed"}, headers=admin.headers)
    assert client.get(f"{A}/me/profile", headers=second.headers).json()["full_name"] == "Second"


def test_admin_preferences(client, admin, customer, make_user):
    prefs = client.get(f"{A}/me/preferences", headers=admin.headers).json()
    assert prefs["theme"] == "system" and prefs["in_app_feedback"] is True
    assert prefs["email_enabled"] is False and prefs["email_delivery_configured"] is False

    saved = client.put(
        f"{A}/me/preferences",
        json={"theme": "dark", "in_app_new_users": False, "email_enabled": True, "email_important_alerts": True},
        headers=admin.headers,
    ).json()
    assert saved["theme"] == "dark" and saved["in_app_new_users"] is False and saved["email_important_alerts"] is True
    assert saved["in_app_feedback"] is True  # untouched
    assert client.get(f"{A}/me/preferences", headers=admin.headers).json()["theme"] == "dark"

    assert client.put(f"{A}/me/preferences", json={"theme": "neon"}, headers=admin.headers).status_code == 422
    assert client.put(f"{A}/me/preferences", json={"bogus": True}, headers=admin.headers).status_code == 422
    other = make_user("admin2@example.test", role="admin")
    assert client.get(f"{A}/me/preferences", headers=other.headers).json()["theme"] == "system"
    assert client.get(f"{A}/me/preferences", headers=customer.headers).status_code == 403


# ------------------------------------------------------------------ usage-derived analytics
def _event(db, user, event_type, filter_id=None, days_ago=0):
    db.execute(
        "insert into public.usage_events (user_id, event_type, filter_id, created_at) "
        "values (%s, %s, %s, now() - make_interval(days => %s))",
        [user.id if user else None, event_type, filter_id, days_ago],
    )


def test_insights_are_empty_not_fabricated_without_data(client, admin):
    body = client.get(f"{A}/dashboard/insights", headers=admin.headers).json()
    assert body["popular_filters"] == [] and body["recent_filters"] == []
    assert body["activity"] == [] and body["subscriptions"] == [] and body["referrals"]["total"] == 0
    assert body["filter_usage"]["views_last_7_days"] == 0
    assert [r["count"] for r in body["registrations"]] == [1]  # the admin account itself
    assert client.get(f"{A}/dashboard/insights", params={"days": 3}, headers=admin.headers).status_code == 422


def test_insights_reflect_real_rows(client, admin, customer, other_customer, make_category, make_filter, make_plan, db):
    cat = make_category("Cat")
    popular = make_filter(cat, "Popular", is_active=True)
    quiet = make_filter(cat, "Quiet", is_active=True)
    make_filter(cat, "Unfinished", is_active=False)
    for _ in range(3):
        _event(db, customer, "filter_applied", popular)
    _event(db, other_customer, "filter_applied", popular)
    _event(db, customer, "filter_applied", quiet)
    _event(db, customer, "filter_viewed", popular)
    _event(db, customer, "photo_captured", popular, days_ago=20)
    _event(db, customer, "filter_applied", popular, days_ago=60)  # outside the windows
    plan = make_plan("Pro")
    db.execute(
        "insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at) "
        "values (%s, %s, now() - interval '1 day', now() + interval '3 days')", [customer.id, plan],
    )
    _refer(db, customer, other_customer)
    client.post("/api/v1/feedback", json={"message": "Hello"}, headers=customer.headers)
    client.patch(f"{A}/app-settings", json={"maintenance_mode": True}, headers=admin.headers)

    body = client.get(f"{A}/dashboard/insights", headers=admin.headers).json()
    assert [(f["filter_name"], f["events"], f["unique_users"]) for f in body["popular_filters"]] == [("Popular", 4, 2), ("Quiet", 1, 1)]
    assert body["recent_filters"][0]["name"] == "Unfinished"
    usage = body["filter_usage"]
    assert (usage["applied_last_7_days"], usage["views_last_7_days"], usage["captured_last_7_days"]) == (5, 1, 0)
    assert (usage["applied_last_30_days"], usage["captured_last_30_days"]) == (5, 1)
    assert sum(d["new_subscriptions"] for d in body["subscriptions"]) == 1
    assert body["referrals"]["total"] == 1 and body["referrals"]["last_7_days"] == 1
    assert sum(d["events"] for d in body["activity"]) == 7  # 5 applies + 1 view + 1 capture; the 60-day-old event is outside the window
    kinds = {a["kind"]: a for a in body["alerts"]}
    assert set(kinds) == {"maintenance", "feedback", "filters_incomplete", "subscriptions_expiring"}
    assert kinds["feedback"]["count"] == 1 and kinds["filters_incomplete"]["count"] == 1


def test_filter_analytics(client, admin, customer, other_customer, make_category, make_filter, db):
    cat = make_category("Cat")
    a = make_filter(cat, "A", is_active=True)
    make_filter(cat, "NeverUsed", is_active=True)
    for _ in range(4):
        _event(db, customer, "filter_viewed", a)
    _event(db, customer, "filter_applied", a)
    _event(db, other_customer, "filter_applied", a)
    _event(db, customer, "photo_captured", a)
    _event(db, customer, "filter_applied", a, days_ago=100)

    report = client.get(f"{A}/reports/filter-analytics", headers=admin.headers).json()
    rows = {r["filter_name"]: r for r in report["rows"]}
    assert rows["A"]["views"] == 4 and rows["A"]["applied"] == 2 and rows["A"]["captured"] == 1
    assert rows["A"]["unique_users"] == 2 and rows["A"]["apply_rate"] == 0.5
    assert rows["NeverUsed"]["views"] == 0 and rows["NeverUsed"]["apply_rate"] is None  # no division, no invention
    assert report["totals"] == {"views": 4, "applied": 2, "captured": 1}
    assert report["rows"][0]["filter_name"] == "A"

    assert client.get(f"{A}/reports/filter-analytics", params={"date_from": "2999-01-02", "date_to": "2999-01-01"}, headers=admin.headers).status_code == 422


def test_trending_compares_with_the_previous_window(client, admin, customer, other_customer, make_category, make_filter, db):
    cat = make_category("Cat")
    hot = make_filter(cat, "Hot", is_active=True)
    warm = make_filter(cat, "Warm", is_active=True)
    retired = make_filter(cat, "Retired", is_active=False, with_assets=True)
    for _ in range(3):
        _event(db, customer, "filter_applied", hot, days_ago=1)
    _event(db, other_customer, "filter_applied", hot, days_ago=2)
    _event(db, customer, "filter_applied", hot, days_ago=9)  # previous window
    _event(db, customer, "filter_applied", warm, days_ago=3)
    _event(db, customer, "filter_applied", warm, days_ago=3)
    _event(db, customer, "filter_applied", retired, days_ago=1)
    _event(db, customer, "filter_viewed", warm, days_ago=1)  # not an apply: ignored
    _event(db, customer, "filter_applied", warm, days_ago=30)  # outside both windows
    client.put(f"{A}/featured-filters/{hot}", json={}, headers=admin.headers)

    body = client.get(f"{A}/reports/trending", params={"window_days": 7}, headers=admin.headers).json()
    assert body["window_days"] == 7 and body["event_type"] == "filter_applied"
    assert [(r["filter_name"], r["events"], r["previous_events"]) for r in body["rows"]] == [("Hot", 4, 1), ("Warm", 2, 0)]
    assert body["rows"][0]["is_featured"] is True and body["rows"][0]["unique_users"] == 2

    inactive_too = client.get(f"{A}/reports/trending", params={"active_only": "false"}, headers=admin.headers).json()
    assert [r["filter_name"] for r in inactive_too["rows"]] == ["Hot", "Warm", "Retired"]
    assert client.get(f"{A}/reports/trending", params={"limit": 1}, headers=admin.headers).json()["rows"][0]["filter_name"] == "Hot"
    assert client.get(f"{A}/reports/trending", params={"window_days": 0}, headers=admin.headers).status_code == 422
