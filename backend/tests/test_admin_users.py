import uuid

A = "/api/v1/admin"


def test_list_users_with_search_filters_and_pagination(client, admin, make_user):
    make_user("alice@example.test", full_name="Alice Smith")
    make_user("bob@example.test", full_name="Bob Jones")
    make_user("carol@example.test", full_name="Carol", is_active=False)

    body = client.get(f"{A}/users", headers=admin.headers).json()
    assert body["total"] == 4  # three above + the admin
    assert {"email", "role", "is_active", "referral_code", "full_name"} <= set(body["items"][0])

    assert client.get(f"{A}/users", params={"q": "alice"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/users", params={"q": "JONES"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/users", params={"q": "%"}, headers=admin.headers).json()["total"] == 0
    assert client.get(f"{A}/users", params={"role": "admin"}, headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/users", params={"is_active": "false"}, headers=admin.headers).json()["total"] == 1

    page = client.get(f"{A}/users", params={"page_size": 3}, headers=admin.headers).json()
    assert len(page["items"]) == 3 and page["total"] == 4


def test_user_detail_includes_subscription_and_activity_counts(client, admin, customer, other_customer, make_plan, db):
    plan = make_plan("Pro")
    db.execute(
        "insert into public.user_subscriptions (user_id, plan_id, starts_at, expires_at) "
        "values (%s, %s, now() - interval '1 day', now() + interval '29 days')",
        [customer.id, plan],
    )
    db.execute(
        "insert into public.referrals (referrer_id, referred_id, referral_code_used) "
        "select %s, %s, referral_code from public.profiles where id = %s",
        [customer.id, other_customer.id, customer.id],
    )
    db.execute("insert into public.user_devices (user_id, platform, push_token) values (%s, 'ios', 'tok')", [customer.id])

    body = client.get(f"{A}/users/{customer.id}", headers=admin.headers).json()
    assert body["current_subscription"]["plan_name"] == "Pro"
    assert body["current_subscription"]["is_valid"] is True
    assert (body["referrals_made"], body["was_referred"], body["registered_devices"]) == (1, False, 1)
    assert client.get(f"{A}/users/{other_customer.id}", headers=admin.headers).json()["was_referred"] is True
    assert client.get(f"{A}/users/{uuid.uuid4()}", headers=admin.headers).status_code == 404


def test_promote_and_demote_take_effect_immediately(client, admin, customer):
    assert client.get(f"{A}/dashboard", headers=customer.headers).status_code == 403
    res = client.patch(f"{A}/users/{customer.id}", json={"role": "admin"}, headers=admin.headers)
    assert res.status_code == 200 and res.json()["role"] == "admin"
    assert client.get(f"{A}/dashboard", headers=customer.headers).status_code == 200

    client.patch(f"{A}/users/{customer.id}", json={"role": "customer"}, headers=admin.headers)
    assert client.get(f"{A}/dashboard", headers=customer.headers).status_code == 403


def test_disabling_a_user_blocks_api_access(client, admin, customer):
    assert client.get("/api/v1/users/me", headers=customer.headers).status_code == 200
    res = client.patch(f"{A}/users/{customer.id}", json={"is_active": False}, headers=admin.headers)
    assert res.json()["is_active"] is False
    blocked = client.get("/api/v1/users/me", headers=customer.headers)
    assert blocked.status_code == 403 and blocked.json()["error"]["code"] == "account_disabled"
    client.patch(f"{A}/users/{customer.id}", json={"is_active": True}, headers=admin.headers)
    assert client.get("/api/v1/users/me", headers=customer.headers).status_code == 200


def test_admin_cannot_change_own_role_or_status(client, admin, db):
    for payload in ({"role": "customer"}, {"is_active": False}):
        res = client.patch(f"{A}/users/{admin.id}", json=payload, headers=admin.headers)
        assert res.status_code == 403, payload
        assert res.json()["error"]["code"] == "cannot_modify_self"
    row = db.execute("select role, is_active from public.profiles where id = %s", [admin.id]).fetchone()
    assert row == {"role": "admin", "is_active": True}
    # Editing harmless fields on yourself is fine.
    assert client.patch(f"{A}/users/{admin.id}", json={"full_name": "Ada L."}, headers=admin.headers).json()["full_name"] == "Ada L."


def test_admin_can_edit_profile_fields(client, admin, customer):
    res = client.patch(f"{A}/users/{customer.id}", json={"full_name": "Renamed", "language_code": "fr"}, headers=admin.headers)
    assert (res.json()["full_name"], res.json()["language_code"]) == ("Renamed", "fr")


def test_admin_user_update_validation(client, admin, customer):
    for payload in ({"role": "superadmin"}, {"email": "x@y.test"}, {"referral_code": "AAAAAAAA"},
                    {"is_active": "maybe"}, {"language_code": "!!"}):
        assert client.patch(f"{A}/users/{customer.id}", json=payload, headers=admin.headers).status_code == 422, payload
    assert client.patch(f"{A}/users/{uuid.uuid4()}", json={"is_active": False}, headers=admin.headers).status_code == 404
    assert client.get(f"{A}/users", params={"role": "boss"}, headers=admin.headers).status_code == 422
