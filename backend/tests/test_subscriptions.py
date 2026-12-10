import uuid
from datetime import datetime, timedelta, timezone

A = "/api/v1/admin"
C = "/api/v1"


def iso(delta_days: float) -> str:
    return (datetime.now(timezone.utc) + timedelta(days=delta_days)).isoformat()


def insert_sub(db, user, plan, *, status="active", start=-1, end=29, platform=None, txn=None):
    return db.execute(
        """insert into public.user_subscriptions (user_id, plan_id, status, starts_at, expires_at, platform, store_transaction_id)
           values (%s, %s, %s, now() + make_interval(days => %s), now() + make_interval(days => %s), %s, %s) returning id""",
        [user.id, plan, status, start, end, platform, txn],
    ).fetchone()["id"]


# ------------------------------------------------------------------ customer
def test_customers_see_only_active_plans(client, customer, make_plan):
    make_plan("Monthly")
    make_plan("Retired", is_active=False)
    body = client.get(f"{C}/subscription-plans", headers=customer.headers).json()
    assert [p["name"] for p in body["items"]] == ["Monthly"]
    assert {"id", "price_amount", "currency_code", "duration_days"} <= set(body["items"][0])
    assert "is_active" not in body["items"][0]


def test_status_without_subscription(client, customer):
    assert client.get(f"{C}/subscriptions/me/status", headers=customer.headers).json() == {
        "is_subscribed": False,
        "subscription": None,
    }


def test_status_reflects_validity_window_and_status(client, db, customer, make_plan):
    plan = make_plan("Pro")
    expired = insert_sub(db, customer, plan, status="expired", start=-60, end=-30)
    elapsed = insert_sub(db, customer, plan, status="active", start=-60, end=-1)  # marked active but past its end
    future = insert_sub(db, customer, plan, status="active", start=5, end=35)
    status = client.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()
    assert status["is_subscribed"] is False

    current = insert_sub(db, customer, plan, status="cancelled", start=-1, end=10)  # cancelled but still valid
    status = client.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()
    assert status["is_subscribed"] is True
    assert status["subscription"]["id"] == str(current)
    assert status["subscription"]["status"] == "cancelled"
    assert status["subscription"]["is_valid"] is True

    history = client.get(f"{C}/subscriptions/me", headers=customer.headers).json()
    assert history["total"] == 4
    by_id = {s["id"]: s for s in history["items"]}
    assert by_id[str(expired)]["is_valid"] is False
    assert by_id[str(elapsed)]["is_valid"] is False
    assert by_id[str(future)]["is_valid"] is False


def test_admin_can_only_cancel_store_subscriptions(client, db, admin, customer, make_plan):
    sid = insert_sub(db, customer, make_plan(), platform="android", txn="GPA.9")
    for body in ({"expires_at": iso(400)}, {"status": "active"}, {"status": "expired"}):
        res = client.patch(f"{A}/subscriptions/{sid}", json=body, headers=admin.headers)
        assert res.status_code == 422 and res.json()["error"]["code"] == "store_subscription_locked", body
    ok = client.patch(f"{A}/subscriptions/{sid}", json={"status": "cancelled"}, headers=admin.headers)
    assert ok.status_code == 200 and ok.json()["status"] == "cancelled" and ok.json()["source"] == "store"


def test_subscription_details_are_private(client, db, customer, other_customer, make_plan):
    plan = make_plan()
    mine = insert_sub(db, customer, plan, platform="android", txn="GPA.1")
    theirs = insert_sub(db, other_customer, plan, platform="ios", txn="apple-1")

    ok = client.get(f"{C}/subscriptions/me/{mine}", headers=customer.headers)
    assert ok.status_code == 200 and ok.json()["source"] == "store" and ok.json()["platform"] == "android"
    assert "store_transaction_id" not in ok.json()
    assert client.get(f"{C}/subscriptions/me/{theirs}", headers=customer.headers).status_code == 404
    assert client.get(f"{C}/subscriptions/me", headers=customer.headers).json()["total"] == 1
    assert client.get(f"{C}/subscriptions/me/status", headers=other_customer.headers).json()["is_subscribed"] is True


def test_purchase_verification_is_not_available_and_never_creates_a_subscription(client, db, customer, make_plan):
    plan = make_plan()
    db.execute("update public.subscription_plans set android_product_id = 'pro_monthly' where id = %s", [plan])
    body = {"platform": "android", "product_id": "pro_monthly", "purchase_token": "fake-token"}
    res = client.post(f"{C}/subscriptions/verify-purchase", json=body, headers=customer.headers)
    assert res.status_code == 501
    assert res.json()["error"]["code"] == "purchase_verification_not_configured"
    assert db.execute("select count(*) as n from public.user_subscriptions").fetchone()["n"] == 0
    assert client.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()["is_subscribed"] is False

    for bad in ({}, {**body, "platform": "windows"}, {**body, "user_id": str(customer.id)}):
        assert client.post(f"{C}/subscriptions/verify-purchase", json=bad, headers=customer.headers).status_code == 422


def test_customers_cannot_use_subscription_admin_endpoints(client, customer, make_plan):
    plan = make_plan()
    assert client.post(f"{A}/subscriptions", json={"user_id": str(customer.id), "plan_id": str(plan)}, headers=customer.headers).status_code == 403
    assert client.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()["is_subscribed"] is False


# ------------------------------------------------------------------ admin: plans
PLAN = {"name": "Monthly", "price_amount": 99, "currency_code": "INR", "duration_days": 30}


def test_plan_lifecycle(client, admin, customer):
    created = client.post(f"{A}/subscription-plans", json={**PLAN, "android_product_id": "pro_m", "ios_product_id": "pro.m"}, headers=admin.headers)
    assert created.status_code == 201
    pid = created.json()["id"]
    assert created.json()["is_active"] is True

    updated = client.patch(f"{A}/subscription-plans/{pid}", json={"price_amount": 149.5, "description": "Best value"}, headers=admin.headers)
    assert updated.json()["price_amount"] == 149.5

    assert client.get(f"{C}/subscription-plans", headers=customer.headers).json()["total"] == 1
    assert client.post(f"{A}/subscription-plans/{pid}/disable", headers=admin.headers).json()["is_active"] is False
    assert client.get(f"{C}/subscription-plans", headers=customer.headers).json()["total"] == 0
    assert client.get(f"{A}/subscription-plans", headers=admin.headers).json()["total"] == 1  # admin still sees it
    assert client.post(f"{A}/subscription-plans/{pid}/enable", headers=admin.headers).json()["is_active"] is True


def test_plan_uniqueness(client, admin):
    client.post(f"{A}/subscription-plans", json={**PLAN, "android_product_id": "pro_m"}, headers=admin.headers)
    dup_name = client.post(f"{A}/subscription-plans", json={**PLAN, "name": "monthly"}, headers=admin.headers)
    assert dup_name.status_code == 409 and dup_name.json()["error"]["code"] == "plan_name_taken"
    dup_product = client.post(f"{A}/subscription-plans", json={**PLAN, "name": "Yearly", "android_product_id": "pro_m"}, headers=admin.headers)
    assert dup_product.status_code == 409 and dup_product.json()["error"]["code"] == "product_id_taken"


def test_plan_validation(client, admin):
    bad = [
        {**PLAN, "price_amount": -1},
        {**PLAN, "currency_code": "inr"},
        {**PLAN, "currency_code": "INRX"},
        {**PLAN, "duration_days": 0},
        {**PLAN, "name": ""},
        {**PLAN, "is_active": False},
        {k: v for k, v in PLAN.items() if k != "price_amount"},
    ]
    for payload in bad:
        assert client.post(f"{A}/subscription-plans", json=payload, headers=admin.headers).status_code == 422, payload
    assert client.patch(f"{A}/subscription-plans/{uuid.uuid4()}", json={"name": "x"}, headers=admin.headers).status_code == 404


# ------------------------------------------------------------------ admin: subscriptions
def test_manual_grant_is_marked_manual_and_unlocks_customer_status(client, admin, customer, make_plan):
    plan = make_plan("Pro", duration_days=30)
    res = client.post(f"{A}/subscriptions", json={"user_id": str(customer.id), "plan_id": str(plan)}, headers=admin.headers)
    assert res.status_code == 201
    body = res.json()
    assert body["source"] == "manual"
    assert body["platform"] is None and body["store_transaction_id"] is None
    assert body["user_email"] == customer.email and body["plan_name"] == "Pro"
    starts, expires = (datetime.fromisoformat(body[k]) for k in ("starts_at", "expires_at"))
    assert (expires - starts) == timedelta(days=30)
    assert client.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()["is_subscribed"] is True


def test_admin_cannot_fabricate_store_purchases(client, admin, customer, make_plan):
    plan = make_plan()
    res = client.post(
        f"{A}/subscriptions",
        json={"user_id": str(customer.id), "plan_id": str(plan), "platform": "ios", "store_transaction_id": "x", "status": "active"},
        headers=admin.headers,
    )
    assert res.status_code == 422


def test_grant_validation(client, admin, customer, make_plan):
    plan = make_plan()
    ok = {"user_id": str(customer.id), "plan_id": str(plan)}
    assert client.post(f"{A}/subscriptions", json={**ok, "user_id": str(uuid.uuid4())}, headers=admin.headers).status_code == 404
    assert client.post(f"{A}/subscriptions", json={**ok, "plan_id": str(uuid.uuid4())}, headers=admin.headers).status_code == 404
    res = client.post(f"{A}/subscriptions", json={**ok, "starts_at": iso(5), "expires_at": iso(1)}, headers=admin.headers)
    assert res.status_code == 422 and res.json()["error"]["code"] == "invalid_validity_window"
    assert client.post(f"{A}/subscriptions", json={**ok, "expires_at": "2030-01-01T00:00:00"}, headers=admin.headers).status_code == 422  # no timezone


def test_subscribers_list_filters_and_details(client, db, admin, customer, other_customer, make_plan):
    pro, basic = make_plan("Pro"), make_plan("Basic")
    s1 = insert_sub(db, customer, pro, platform="android", txn="t1")
    insert_sub(db, other_customer, basic, status="expired", start=-60, end=-30)

    everything = client.get(f"{A}/subscriptions", headers=admin.headers).json()
    assert everything["total"] == 2
    assert client.get(f"{A}/subscriptions", params={"plan_id": str(pro)}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/subscriptions", params={"status": "expired"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/subscriptions", params={"only_valid": "true"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/subscriptions", params={"user_id": str(other_customer.id)}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/subscriptions", params={"status": "paid"}, headers=admin.headers).status_code == 422

    detail = client.get(f"{A}/subscriptions/{s1}", headers=admin.headers).json()
    assert detail["store_transaction_id"] == "t1" and detail["user_full_name"] == "Casey Customer"
    assert client.get(f"{A}/subscriptions/{uuid.uuid4()}", headers=admin.headers).status_code == 404


def test_admin_updates_subscription(client, db, admin, customer, make_plan):
    sid = insert_sub(db, customer, make_plan())
    cancelled = client.patch(f"{A}/subscriptions/{sid}", json={"status": "cancelled"}, headers=admin.headers).json()
    assert cancelled["status"] == "cancelled" and cancelled["cancelled_at"] is not None
    assert cancelled["is_valid"] is True  # cancelled subscriptions stay valid until they expire

    extended = client.patch(f"{A}/subscriptions/{sid}", json={"expires_at": iso(90)}, headers=admin.headers).json()
    assert datetime.fromisoformat(extended["expires_at"]) > datetime.now(timezone.utc) + timedelta(days=89)

    ended = client.patch(f"{A}/subscriptions/{sid}", json={"status": "expired", "expires_at": iso(-1)}, headers=admin.headers).json()
    assert ended["is_valid"] is False
    assert client.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()["is_subscribed"] is False

    assert client.patch(f"{A}/subscriptions/{sid}", json={"expires_at": iso(-400)}, headers=admin.headers).status_code == 422
    assert client.patch(f"{A}/subscriptions/{sid}", json={"user_id": str(uuid.uuid4())}, headers=admin.headers).status_code == 422
    assert client.patch(f"{A}/subscriptions/{uuid.uuid4()}", json={"status": "expired"}, headers=admin.headers).status_code == 404
