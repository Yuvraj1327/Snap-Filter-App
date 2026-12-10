import uuid
from datetime import date, datetime, timedelta, timezone

C = "/api/v1"
A = "/api/v1/admin"


def add_event(db, user, event_type, *, filter_id=None, platform=None, days_ago=0):
    db.execute(
        """insert into public.usage_events (user_id, event_type, filter_id, platform, created_at)
           values (%s, %s, %s, %s, now() - make_interval(days => %s))""",
        [user.id if user else None, event_type, filter_id, platform, days_ago],
    )


# ------------------------------------------------------------------ recording events
def test_record_usage_event(client, db, customer, make_category, make_filter):
    fid = make_filter(make_category())
    res = client.post(
        f"{C}/usage/events",
        json={"event_type": "filter_applied", "filter_id": str(fid), "platform": "android", "metadata": {"camera": "front"}},
        headers=customer.headers,
    )
    assert res.status_code == 201
    row = db.execute("select user_id, event_type, filter_id, platform, metadata from public.usage_events").fetchone()
    assert row["user_id"] == customer.id  # taken from the token
    assert (row["event_type"], row["filter_id"], row["platform"]) == ("filter_applied", fid, "android")
    assert row["metadata"] == {"camera": "front"}


def test_usage_event_validation(client, db, customer):
    bad_bodies = [
        {},
        {"event_type": "made_up_event"},
        {"event_type": "app_open", "user_id": str(uuid.uuid4())},  # cannot record for someone else
        {"event_type": "app_open", "platform": "windows"},
        {"event_type": "app_open", "metadata": {"blob": "x" * 5000}},
        {"event_type": "app_open", "metadata": "string"},
        {"event_type": "filter_applied", "filter_id": "nope"},
    ]
    for body in bad_bodies:
        assert client.post(f"{C}/usage/events", json=body, headers=customer.headers).status_code == 422, body
    res = client.post(f"{C}/usage/events", json={"event_type": "filter_applied", "filter_id": str(uuid.uuid4())}, headers=customer.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "filter_not_found"
    assert db.execute("select count(*) as n from public.usage_events").fetchone()["n"] == 0
    assert client.post(f"{C}/usage/events", json={"event_type": "app_open"}).status_code == 401


# ------------------------------------------------------------------ dashboard
def test_dashboard_on_an_empty_system(client, admin):
    body = client.get(f"{A}/dashboard", headers=admin.headers).json()
    assert body["users"]["total"] == 1 and body["users"]["admins"] == 1
    assert body["subscriptions"] == {"total_records": 0, "active_now": 0, "expiring_in_7_days": 0, "by_plan": []}
    assert body["catalog"] == {"categories_total": 0, "categories_active": 0, "filters_total": 0, "filters_active": 0}
    assert body["usage"]["events_last_30_days"] == 0
    assert body["downloads"]["available"] is False
    assert "does not measure app downloads" in body["downloads"]["note"]


def test_dashboard_aggregates_real_data(client, db, admin, customer, other_customer, make_category, make_filter, make_plan):
    cat = make_category()
    f1 = make_filter(cat)
    make_filter(cat, is_active=False)
    make_category(is_active=False)
    db.execute("update public.profiles set created_at = now() - interval '40 days' where id = %s", [other_customer.id])
    db.execute("update public.profiles set is_active = false where id = %s", [other_customer.id])

    pro, basic = make_plan("Pro"), make_plan("Basic")
    db.execute(
        """insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at) values
             (%s, %s, now() - interval '1 day', now() + interval '3 days'),
             (%s, %s, now() - interval '60 days', now() - interval '30 days')""",
        [customer.id, pro, other_customer.id, basic],
    )
    add_event(db, customer, "filter_applied", filter_id=f1)
    add_event(db, customer, "filter_applied", filter_id=f1, days_ago=2)
    add_event(db, other_customer, "app_open", days_ago=20)
    add_event(db, other_customer, "app_open", days_ago=45)  # outside the 30-day window

    body = client.get(f"{A}/dashboard", headers=admin.headers).json()
    assert body["users"] == {"total": 3, "active": 2, "admins": 1, "new_last_7_days": 2, "new_last_30_days": 2}
    assert body["subscriptions"]["total_records"] == 2
    assert body["subscriptions"]["active_now"] == 1
    assert body["subscriptions"]["expiring_in_7_days"] == 1
    assert {p["plan_name"]: p["active_subscribers"] for p in body["subscriptions"]["by_plan"]} == {"Pro": 1, "Basic": 0}
    assert body["catalog"] == {"categories_total": 2, "categories_active": 1, "filters_total": 2, "filters_active": 1}
    assert body["usage"]["events_last_7_days"] == 2
    assert body["usage"]["events_last_30_days"] == 3
    assert body["usage"]["active_users_last_7_days"] == 1
    assert body["usage"]["active_users_last_30_days"] == 2
    assert body["usage"]["top_event_types_last_30_days"][0] == {"event_type": "filter_applied", "events": 2}


# ------------------------------------------------------------------ reports
def test_usage_report(client, db, admin, customer, other_customer):
    add_event(db, customer, "app_open", platform="android")
    add_event(db, other_customer, "app_open", platform="ios")
    add_event(db, customer, "filter_applied", days_ago=1)
    add_event(db, customer, "app_open", days_ago=40)  # outside the default range

    body = client.get(f"{A}/reports/usage", headers=admin.headers).json()
    assert body["total_events"] == 3 and body["unique_users"] == 2
    today = datetime.now(timezone.utc).date().isoformat()
    assert {"day": today, "event_type": "app_open", "events": 2, "unique_users": 2} in body["series"]

    only = client.get(f"{A}/reports/usage", params={"event_type": "app_open", "platform": "ios"}, headers=admin.headers).json()
    assert only["total_events"] == 1

    start = (date.today() - timedelta(days=45)).isoformat()
    end = (date.today() - timedelta(days=35)).isoformat()
    old = client.get(f"{A}/reports/usage", params={"date_from": start, "date_to": end}, headers=admin.headers).json()
    assert old["total_events"] == 1 and old["date_from"] == start


def test_filter_usage_report_ranks_filters(client, db, admin, customer, other_customer, make_category, make_filter):
    cat = make_category()
    popular, quiet = make_filter(cat, "Popular"), make_filter(cat, "Quiet")
    for user in (customer, other_customer):
        add_event(db, user, "filter_applied", filter_id=popular)
    add_event(db, customer, "filter_applied", filter_id=popular)
    add_event(db, customer, "filter_applied", filter_id=quiet)
    add_event(db, customer, "filter_viewed", filter_id=quiet)
    add_event(db, customer, "app_open")  # not tied to a filter

    rows = client.get(f"{A}/reports/filters", headers=admin.headers).json()["rows"]
    assert [(r["filter_name"], r["events"], r["unique_users"]) for r in rows] == [("Popular", 3, 2), ("Quiet", 1, 1)]
    viewed = client.get(f"{A}/reports/filters", params={"event_type": "filter_viewed"}, headers=admin.headers).json()["rows"]
    assert [r["filter_name"] for r in viewed] == ["Quiet"]
    assert len(client.get(f"{A}/reports/filters", params={"limit": 1}, headers=admin.headers).json()["rows"]) == 1


def test_user_growth_report(client, db, admin, customer, other_customer):
    db.execute("update public.profiles set created_at = now() - interval '3 days' where id = %s", [other_customer.id])
    body = client.get(f"{A}/reports/users", headers=admin.headers).json()
    assert body["total_registered"] == 3  # admin + customer + other_customer
    assert sum(p["count"] for p in body["series"]) == 3 and len(body["series"]) == 2


def test_downloads_report_never_invents_data(client, db, admin, customer):
    empty = client.get(f"{A}/reports/downloads", headers=admin.headers).json()
    assert empty["data_available"] is False
    assert empty["total_first_opens"] == 0 and empty["series"] == []
    assert "App Store Connect" in empty["note"]

    add_event(db, customer, "first_open", platform="android")
    add_event(db, customer, "app_open", platform="android")  # not a download signal
    body = client.get(f"{A}/reports/downloads", headers=admin.headers).json()
    assert body["data_available"] is True and body["total_first_opens"] == 1
    assert body["series"][0]["platform"] == "android"
    assert client.get(f"{A}/dashboard", headers=admin.headers).json()["downloads"]["available"] is True


def test_report_date_validation(client, admin):
    today = date.today()
    bad = [
        {"date_from": str(today), "date_to": str(today - timedelta(days=1))},
        {"date_from": str(today - timedelta(days=400)), "date_to": str(today)},
        {"date_from": "yesterday"},
    ]
    for params in bad:
        for path in ("reports/usage", "reports/users", "reports/downloads", "reports/filters"):
            assert client.get(f"{A}/{path}", params=params, headers=admin.headers).status_code == 422, (path, params)
    assert client.get(f"{A}/reports/usage", params={"platform": "symbian"}, headers=admin.headers).status_code == 422
    assert client.get(f"{A}/reports/filters", params={"limit": 0}, headers=admin.headers).status_code == 422
