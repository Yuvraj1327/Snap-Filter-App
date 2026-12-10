"""POST /subscriptions/verify-purchase: what gets recorded depends only on the store's answer."""

from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient

from app.core.exceptions import UnprocessableError
from app.integrations.purchases import VerifiedPurchase
from app.main import create_app

C = "/api/v1"
NOW = datetime.now(timezone.utc)


class FakeVerifier:
    """Stands in for the store: returns whatever the test says the store would."""

    def __init__(self) -> None:
        self.result: VerifiedPurchase | None = None
        self.error: Exception | None = None
        self.calls: list[tuple[str, str, str]] = []

    def verify(self, platform, product_id, proof):
        self.calls.append((platform, product_id, proof))
        if self.error:
            raise self.error
        assert self.result is not None
        return self.result


def purchase(txn="GPA.1", state="active", start=-1, end=30, hint=None, platform="android", product="pro_monthly"):
    return VerifiedPurchase(
        platform=platform,
        product_id=product,
        store_transaction_id=txn,
        starts_at=NOW + timedelta(days=start),
        expires_at=NOW + timedelta(days=end),
        state=state,
        cancelled_at=NOW if state == "cancelled" else None,
        account_hint=hint,
    )


@pytest.fixture
def verifier():
    return FakeVerifier()


@pytest.fixture
def api(settings, storage, push, db, verifier):
    with TestClient(create_app(settings, storage=storage, push_provider=push, purchase_verifier=verifier)) as c:
        yield c


@pytest.fixture
def plan(db, make_plan):
    plan_id = make_plan("Pro Monthly")
    db.execute(
        "update public.subscription_plans set android_product_id = 'pro_monthly', ios_product_id = 'pro_monthly_ios' where id = %s",
        [plan_id],
    )
    return plan_id


def verify(api, user, platform="android", product="pro_monthly", token="tok"):
    return api.post(
        f"{C}/subscriptions/verify-purchase",
        json={"platform": platform, "product_id": product, "purchase_token": token},
        headers=user.headers,
    )


def test_verified_purchase_creates_a_store_subscription_with_the_stores_dates(api, db, customer, plan, verifier):
    verifier.result = purchase()
    res = verify(api, customer)
    assert res.status_code == 200, res.text
    body = res.json()
    assert (body["status"], body["is_valid"], body["source"], body["platform"]) == ("active", True, "store", "android")
    assert body["plan_name"] == "Pro Monthly"
    assert verifier.calls == [("android", "pro_monthly", "tok")]
    row = db.execute("select user_id, store_transaction_id, platform from public.user_subscriptions").fetchone()
    assert (row["user_id"], row["store_transaction_id"], row["platform"]) == (customer.id, "GPA.1", "android")
    assert api.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()["is_subscribed"] is True


def test_the_client_cannot_choose_the_validity_or_plan(api, customer, plan, verifier):
    verifier.result = purchase(end=3)
    res = api.post(
        f"{C}/subscriptions/verify-purchase",
        json={"platform": "android", "product_id": "pro_monthly", "purchase_token": "t", "expires_at": "2099-01-01T00:00:00Z"},
        headers=customer.headers,
    )
    assert res.status_code == 422  # unknown fields are rejected outright
    ok = verify(api, customer)
    assert datetime.fromisoformat(ok.json()["expires_at"]) < NOW + timedelta(days=4)


def test_repeating_verification_refreshes_the_same_row_not_a_duplicate(api, db, customer, plan, verifier):
    verifier.result = purchase(end=30)
    first = verify(api, customer).json()
    verifier.result = purchase(end=60)  # renewal seen by the store
    second = verify(api, customer).json()
    assert first["id"] == second["id"]
    assert datetime.fromisoformat(second["expires_at"]) > datetime.fromisoformat(first["expires_at"])
    assert db.execute("select count(*) as n from public.user_subscriptions").fetchone()["n"] == 1


def test_cancelled_purchase_stays_valid_until_expiry_and_expired_is_not_valid(api, customer, plan, verifier):
    verifier.result = purchase(state="cancelled", end=10)
    cancelled = verify(api, customer).json()
    assert (cancelled["status"], cancelled["is_valid"]) == ("cancelled", True)
    assert cancelled["cancelled_at"] is not None

    verifier.result = purchase(state="expired", start=-40, end=-1)
    expired = verify(api, customer).json()
    assert (expired["status"], expired["is_valid"]) == ("expired", False)
    assert api.get(f"{C}/subscriptions/me/status", headers=customer.headers).json()["is_subscribed"] is False


def test_a_purchase_cannot_be_claimed_by_a_second_account(api, db, customer, other_customer, plan, verifier):
    verifier.result = purchase(txn="GPA.shared")
    assert verify(api, customer).status_code == 200
    res = verify(api, other_customer)
    assert res.status_code == 409 and res.json()["error"]["code"] == "purchase_already_claimed"
    assert db.execute("select count(*) as n from public.user_subscriptions").fetchone()["n"] == 1
    assert api.get(f"{C}/subscriptions/me/status", headers=other_customer.headers).json()["is_subscribed"] is False


def test_purchase_tagged_for_a_different_account_is_refused(api, db, customer, other_customer, plan, verifier):
    verifier.result = purchase(hint=str(other_customer.id))
    res = verify(api, customer)
    assert res.status_code == 409 and res.json()["error"]["code"] == "purchase_belongs_to_another_account"
    assert db.execute("select count(*) as n from public.user_subscriptions").fetchone()["n"] == 0
    verifier.result = purchase(hint=str(customer.id).upper())  # the right account, any case
    assert verify(api, customer).status_code == 200


def test_ios_purchases_map_through_the_ios_product_id(api, customer, plan, verifier):
    verifier.result = purchase(platform="ios", txn="2000000000001", product="pro_monthly_ios")
    res = verify(api, customer, platform="ios", product="pro_monthly_ios", token="jws")
    assert res.status_code == 200 and res.json()["platform"] == "ios"


def test_unknown_or_inactive_products_are_refused_before_asking_the_store(api, db, customer, plan, verifier):
    res = verify(api, customer, product="made_up")
    assert res.status_code == 422 and res.json()["error"]["code"] == "unknown_product"
    db.execute("update public.subscription_plans set is_active = false")
    assert verify(api, customer).status_code == 422
    assert verifier.calls == []


def test_a_store_rejection_creates_nothing(api, db, customer, plan, verifier):
    verifier.error = UnprocessableError("The store did not recognise this purchase.", code="invalid_purchase")
    res = verify(api, customer)
    assert res.status_code == 422 and res.json()["error"]["code"] == "invalid_purchase"
    assert db.execute("select count(*) as n from public.user_subscriptions").fetchone()["n"] == 0


def test_requires_authentication(api, plan):
    res = api.post(f"{C}/subscriptions/verify-purchase", json={"platform": "android", "product_id": "p", "purchase_token": "t"})
    assert res.status_code == 401
