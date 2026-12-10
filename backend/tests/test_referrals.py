import psycopg
import pytest

R = "/api/v1/referrals"


def code_of(db, user) -> str:
    return db.execute("select referral_code from public.profiles where id = %s", [user.id]).fetchone()["referral_code"]


def test_every_user_has_a_referral_code(client, db, customer):
    body = client.get(f"{R}/me", headers=customer.headers).json()
    assert body["referral_code"] == code_of(db, customer)
    assert (body["total_referred"], body["was_referred"]) == (0, False)


def test_validate_code(client, db, customer, other_customer):
    code = code_of(db, customer)
    assert client.post(f"{R}/validate", json={"code": code}, headers=other_customer.headers).json() == {"valid": True}
    assert client.post(f"{R}/validate", json={"code": f"  {code.lower()} "}, headers=other_customer.headers).json() == {"valid": True}
    for bad in ("ZZZZZZZZ", "short", "has space!", "x" * 20):
        assert client.post(f"{R}/validate", json={"code": bad}, headers=other_customer.headers).json() == {"valid": False}


def test_codes_of_disabled_users_are_invalid(client, db, customer, other_customer):
    db.execute("update public.profiles set is_active = false where id = %s", [customer.id])
    res = client.post(f"{R}/validate", json={"code": code_of(db, customer)}, headers=other_customer.headers)
    assert res.json() == {"valid": False}


def test_apply_referral_code(client, db, customer, other_customer):
    res = client.post(f"{R}/apply", json={"code": code_of(db, customer)}, headers=other_customer.headers)
    assert res.status_code == 201
    assert res.json()["referral_code_used"] == code_of(db, customer)

    row = db.execute("select referrer_id, referred_id from public.referrals").fetchone()
    assert (row["referrer_id"], row["referred_id"]) == (customer.id, other_customer.id)

    # Referrer sees it; the referred user is marked as referred.
    assert client.get(f"{R}/me", headers=customer.headers).json()["total_referred"] == 1
    assert client.get(f"{R}/me", headers=other_customer.headers).json()["was_referred"] is True
    history = client.get(f"{R}/me/history", headers=customer.headers).json()
    assert history["total"] == 1 and set(history["items"][0]) == {"id", "created_at"}
    assert client.get(f"{R}/me/history", headers=other_customer.headers).json()["total"] == 0


def test_cannot_apply_own_code(client, db, customer):
    res = client.post(f"{R}/apply", json={"code": code_of(db, customer)}, headers=customer.headers)
    assert res.status_code == 400
    assert res.json()["error"]["code"] == "self_referral"
    assert db.execute("select count(*) as n from public.referrals").fetchone()["n"] == 0


def test_cannot_apply_a_second_code(client, db, customer, other_customer, make_user):
    third = make_user("third@example.test")
    assert client.post(f"{R}/apply", json={"code": code_of(db, customer)}, headers=other_customer.headers).status_code == 201
    for code in (code_of(db, customer), code_of(db, third)):
        res = client.post(f"{R}/apply", json={"code": code}, headers=other_customer.headers)
        assert res.status_code == 409
        assert res.json()["error"]["code"] == "referral_already_applied"
    assert db.execute("select count(*) as n from public.referrals").fetchone()["n"] == 1


def test_invalid_code_is_rejected(client, customer):
    for bad in ("ZZZZZZZZ", "nope", "bad code!"):
        res = client.post(f"{R}/apply", json={"code": bad}, headers=customer.headers)
        assert res.status_code == 422, bad
        assert res.json()["error"]["code"] == "invalid_referral_code"


def test_disabled_referrer_code_cannot_be_applied(client, db, customer, other_customer):
    db.execute("update public.profiles set is_active = false where id = %s", [customer.id])
    res = client.post(f"{R}/apply", json={"code": code_of(db, customer)}, headers=other_customer.headers)
    assert res.status_code == 422


def test_clients_cannot_name_the_referrer_or_referred_user(client, db, customer, other_customer):
    payload = {"code": code_of(db, customer), "referred_id": str(customer.id), "referrer_id": str(other_customer.id)}
    assert client.post(f"{R}/apply", json=payload, headers=other_customer.headers).status_code == 422
    assert client.post(f"{R}/apply", json={}, headers=other_customer.headers).status_code == 422
    assert client.post(f"{R}/apply", json={"code": ""}, headers=other_customer.headers).status_code == 422


def test_database_constraints_back_up_the_rules(db, customer, other_customer):
    """Even bypassing the API, the schema forbids self-referral and duplicate referral."""
    code = code_of(db, customer)
    with pytest.raises(psycopg.errors.CheckViolation):
        db.execute(
            "insert into public.referrals (referrer_id, referred_id, referral_code_used) values (%s, %s, %s)",
            [customer.id, customer.id, code],
        )
    db.execute(
        "insert into public.referrals (referrer_id, referred_id, referral_code_used) values (%s, %s, %s)",
        [customer.id, other_customer.id, code],
    )
    with pytest.raises(psycopg.errors.UniqueViolation):
        db.execute(
            "insert into public.referrals (referrer_id, referred_id, referral_code_used) values (%s, %s, %s)",
            [customer.id, other_customer.id, code],
        )


def test_referral_endpoints_require_authentication(client):
    assert client.get(f"{R}/me").status_code == 401
    assert client.post(f"{R}/apply", json={"code": "ABCDEFGH"}).status_code == 401
    assert client.post(f"{R}/validate", json={"code": "ABCDEFGH"}).status_code == 401
