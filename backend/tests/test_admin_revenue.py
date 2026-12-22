"""Admin revenue: figures come only from store-verified subscriptions priced at their plan's reference price. Manual grants are
never revenue, currencies are never mixed, an empty system reports empty (never invented numbers), and every endpoint is admin-only."""

import uuid
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient

from app.integrations.purchases import CompositePurchaseVerifier
from app.main import create_app

A = "/api/v1/admin/revenue"
NOW = datetime.now(timezone.utc)


@pytest.fixture
def add_sub(db):
    """A subscription row. `store=True` = created from a verified store purchase; otherwise a manual admin grant."""

    def _add(user, plan, *, store=True, platform="android", created=None, status="active", days=30) -> uuid.UUID:
        txn = f"GPA.{uuid.uuid4().hex[:10]}" if store else None
        sub_id = db.execute(
            """insert into public.user_subscriptions (user_id, plan_id, status, platform, store_transaction_id, starts_at, expires_at)
               values (%s, %s, %s, %s, %s, %s, %s) returning id""",
            [user.id, plan, status, platform if store else None, txn, NOW - timedelta(days=1), NOW + timedelta(days=days)],
        ).fetchone()["id"]
        if created:
            db.execute("update public.user_subscriptions set created_at = %s where id = %s", [created, sub_id])
        return sub_id

    return _add


@pytest.fixture
def priced_plan(db):
    def _plan(name, price, currency="INR", android="p_", ios=None) -> uuid.UUID:
        return db.execute(
            """insert into public.subscription_plans (name, price_amount, currency_code, duration_days, android_product_id, ios_product_id)
               values (%s, %s, %s, 30, %s, %s) returning id""",
            [name, price, currency, f"{android}{uuid.uuid4().hex[:6]}" if android else None, ios],
        ).fetchone()["id"]

    return _plan


def get(client, admin, path, **params):
    res = client.get(f"{A}{path}", params=params, headers=admin.headers)
    assert res.status_code == 200, res.text
    return res.json()


# ------------------------------------------------------------------------------------------ access
@pytest.mark.parametrize("path", ["/monetization", "/overview", "/transactions"])
def test_revenue_is_admin_only(client, customer, admin, path):
    assert client.get(f"{A}{path}").status_code == 401
    assert client.get(f"{A}{path}", headers=customer.headers).status_code == 403
    assert client.get(f"{A}{path}", headers=admin.headers).status_code == 200


# ------------------------------------------------------------------------------------------ nothing recorded
def test_an_empty_system_reports_no_revenue_and_what_is_missing(client, admin):
    body = get(client, admin, "/overview")
    for key in ("all_time", "this_month", "this_year", "selected_range", "daily", "monthly", "yearly", "by_platform", "by_plan"):
        assert body[key] == [], key
    assert body["manual_grants_in_range"] == 0
    m = body["monetization"]
    assert m["has_revenue_data"] is False and m["store_transactions"] == 0 and m["manual_grants"] == 0
    assert m["google_play_verification"] is False and m["app_store_verification"] is False
    assert m["amount_basis"] == "plan_reference_price" and m["amounts_are_estimates"] is True
    assert [i["code"] for i in m["missing_integrations"]] == ["store_verification", "store_products", "payment_ledger"]
    assert get(client, admin, "/transactions") == {"items": [], "total": 0, "page": 1, "page_size": 20}


def test_configured_stores_and_linked_plans_are_reported_truthfully(settings, storage, push, db, admin, priced_plan):
    class Stub:
        def verify(self, *a): ...  # never called here

    for verifier, expected in (
        (CompositePurchaseVerifier(Stub(), None), (True, False)),
        (CompositePurchaseVerifier(None, Stub()), (False, True)),
        (CompositePurchaseVerifier(Stub(), Stub()), (True, True)),
    ):
        with TestClient(create_app(settings, storage=storage, push_provider=push, purchase_verifier=verifier)) as c:
            m = c.get(f"{A}/monetization", headers=admin.headers).json()
        assert (m["google_play_verification"], m["app_store_verification"]) == expected
        assert "store_verification" not in [i["code"] for i in m["missing_integrations"]]
    priced_plan("Linked", 99)
    with TestClient(create_app(settings, storage=storage, push_provider=push, purchase_verifier=verifier)) as c:
        m = c.get(f"{A}/monetization", headers=admin.headers).json()
    assert (m["plans_total"], m["plans_with_store_product"]) == (1, 1)
    assert "store_products" not in [i["code"] for i in m["missing_integrations"]]
    assert m["missing_integrations"][-1]["code"] == "payment_ledger"  # amounts stay estimates until a ledger exists


# ------------------------------------------------------------------------------------------ figures
def test_only_store_purchases_count_priced_at_the_plan_and_manual_grants_do_not(client, admin, make_user, add_sub, priced_plan):
    pro = priced_plan("Pro Monthly", 199)
    year = priced_plan("Pro Yearly", 1499)
    u1, u2 = make_user("a@example.test"), make_user("b@example.test")
    add_sub(u1, pro)
    add_sub(u2, pro, platform="ios")
    add_sub(u2, year)
    add_sub(u1, year, store=False)  # an admin gift: not revenue
    body = get(client, admin, "/overview")
    assert body["all_time"] == [{"currency": "INR", "amount": 199 + 199 + 1499, "transactions": 3}]
    assert body["this_month"] == body["all_time"] and body["this_year"] == body["all_time"] and body["selected_range"] == body["all_time"]
    assert body["manual_grants_in_range"] == 1 and body["monetization"]["manual_grants"] == 1
    assert body["monetization"]["store_transactions"] == 3 and body["monetization"]["has_revenue_data"] is True
    by_platform = {(r["platform"], r["currency"]): (r["amount"], r["transactions"]) for r in body["by_platform"]}
    assert by_platform == {("android", "INR"): (199 + 1499, 2), ("ios", "INR"): (199, 1)}
    by_plan = {r["plan_name"]: (r["amount"], r["transactions"]) for r in body["by_plan"]}
    assert by_plan == {"Pro Monthly": (398, 2), "Pro Yearly": (1499, 1)}
    assert [r["plan_name"] for r in body["by_plan"]] == ["Pro Yearly", "Pro Monthly"]  # largest first


def test_currencies_are_never_added_together(client, admin, make_user, add_sub, priced_plan):
    inr, usd = priced_plan("India", 199, "INR"), priced_plan("Global", 4.99, "USD")
    u = make_user("a@example.test")
    add_sub(u, inr)
    add_sub(u, usd)
    add_sub(u, usd)
    totals = {t["currency"]: (t["amount"], t["transactions"]) for t in get(client, admin, "/overview")["all_time"]}
    assert totals == {"INR": (199, 1), "USD": (9.98, 2)}


def test_months_years_and_the_selected_range_follow_the_recorded_date(client, admin, make_user, add_sub, priced_plan):
    plan = priced_plan("Pro", 100)
    u = make_user("a@example.test")
    this_month = NOW.replace(day=1, hour=12, minute=0, second=0, microsecond=0)
    last_month = (this_month - timedelta(days=3)).replace(day=10)
    two_years_ago = NOW.replace(year=NOW.year - 2, month=6, day=15, hour=12)
    add_sub(u, plan, created=this_month)
    add_sub(u, plan, created=this_month)
    add_sub(u, plan, created=last_month)
    add_sub(u, plan, created=two_years_ago)
    body = get(client, admin, "/overview")
    assert body["all_time"][0]["transactions"] == 4
    assert body["this_month"] == [{"currency": "INR", "amount": 200, "transactions": 2}]
    months = {m["month"]: m["transactions"] for m in body["monthly"]}
    assert months[this_month.strftime("%Y-%m")] == 2 and months[last_month.strftime("%Y-%m")] == 1
    assert two_years_ago.strftime("%Y-%m") not in months  # older than the 12 months shown
    years = {y["year"]: y["transactions"] for y in body["yearly"]}
    assert years[two_years_ago.year] == 1 and sum(years.values()) == 4

    # the selected range only covers what was recorded inside it
    day = two_years_ago.date().isoformat()
    ranged = get(client, admin, "/overview", date_from=day, date_to=day)
    assert ranged["selected_range"] == [{"currency": "INR", "amount": 100, "transactions": 1}]
    assert ranged["daily"] == [{"day": day, "currency": "INR", "amount": 100, "transactions": 1}]
    assert ranged["all_time"][0]["transactions"] == 4  # all-time ignores the range
    assert ranged["date_from"] == day and ranged["date_to"] == day


def test_the_range_is_inclusive_of_its_last_day_and_validated(client, admin, make_user, add_sub, priced_plan):
    plan = priced_plan("Pro", 100)
    u = make_user("a@example.test")
    noon = datetime(2026, 3, 10, 23, 59, tzinfo=timezone.utc)
    add_sub(u, plan, created=noon)
    assert get(client, admin, "/overview", date_from="2026-03-10", date_to="2026-03-10")["selected_range"][0]["transactions"] == 1
    assert get(client, admin, "/overview", date_from="2026-03-11", date_to="2026-03-12")["selected_range"] == []
    assert client.get(f"{A}/overview", params={"date_from": "2026-03-12", "date_to": "2026-03-10"}, headers=admin.headers).status_code == 422
    assert client.get(f"{A}/overview", params={"date_from": "2020-01-01", "date_to": "2026-03-10"}, headers=admin.headers).status_code == 422
    assert client.get(f"{A}/overview", params={"date_from": "garbage"}, headers=admin.headers).status_code == 422


# ------------------------------------------------------------------------------------------ transactions
def test_transactions_list_store_purchases_only_newest_first_with_filters(client, admin, make_user, add_sub, priced_plan):
    pro, year = priced_plan("Pro Monthly", 199), priced_plan("Pro Yearly", 1499)
    ann, bob = make_user("ann@example.test"), make_user("bob@example.test")
    old = NOW - timedelta(days=5)
    add_sub(ann, pro, created=old)
    add_sub(bob, year, platform="ios")
    add_sub(bob, pro, store=False)
    page = get(client, admin, "/transactions")
    assert page["total"] == 2
    assert [(t["user_email"], t["plan_name"], t["platform"], t["amount"], t["currency"]) for t in page["items"]] == [
        ("bob@example.test", "Pro Yearly", "ios", 1499, "INR"),
        ("ann@example.test", "Pro Monthly", "android", 199, "INR"),
    ]
    first = page["items"][0]
    assert first["amount_basis"] == "plan_reference_price" and first["store_transaction_id"] and first["is_valid"] is True

    assert get(client, admin, "/transactions", platform="android")["total"] == 1
    assert get(client, admin, "/transactions", plan_id=str(year))["total"] == 1
    assert get(client, admin, "/transactions", q="ANN@")["total"] == 1
    assert get(client, admin, "/transactions", q=first["store_transaction_id"][:8])["total"] == 1
    assert get(client, admin, "/transactions", q="%")["total"] == 0  # wildcards are escaped
    ranged = get(client, admin, "/transactions", date_from=NOW.date().isoformat(), date_to=NOW.date().isoformat())
    assert [t["user_email"] for t in ranged["items"]] == ["bob@example.test"]
    assert get(client, admin, "/transactions", page_size=1, page=2)["items"][0]["user_email"] == "ann@example.test"
    assert client.get(f"{A}/transactions", params={"platform": "web"}, headers=admin.headers).status_code == 422


def test_a_deleted_user_takes_their_purchase_out_of_the_figures(client, admin, make_user, add_sub, priced_plan, db):
    plan = priced_plan("Pro", 100)
    u = make_user("gone@example.test")
    add_sub(u, plan)
    assert get(client, admin, "/overview")["all_time"][0]["transactions"] == 1
    db.execute("delete from auth.users where id = %s", [u.id])  # cascades to profiles and subscriptions
    assert get(client, admin, "/overview")["all_time"] == []
