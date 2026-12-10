ME = "/api/v1/users/me"


def test_get_current_user(client, customer, admin):
    me = client.get(ME, headers=customer.headers).json()
    assert me["id"] == str(customer.id)
    assert me["email"] == customer.email
    assert me["role"] == "customer"
    assert me["is_admin"] is False

    assert client.get(ME, headers=admin.headers).json()["is_admin"] is True


def test_get_profile(client, customer):
    res = client.get(f"{ME}/profile", headers=customer.headers)
    assert res.status_code == 200
    body = res.json()
    assert body["full_name"] == "Casey Customer"
    assert body["language_code"] == "en"
    assert len(body["referral_code"]) == 8
    assert "role" not in body


def test_update_profile(client, db, customer, other_customer):
    res = client.patch(
        f"{ME}/profile", json={"full_name": "  Casey C.  ", "language_code": "hi"}, headers=customer.headers
    )
    assert res.status_code == 200
    assert res.json()["full_name"] == "Casey C."
    assert res.json()["language_code"] == "hi"

    # Another account is untouched.
    row = db.execute("select full_name, language_code from public.profiles where id = %s", [other_customer.id]).fetchone()
    assert row == {"full_name": "Olivia Other", "language_code": "en"}


def test_empty_update_changes_nothing(client, customer):
    res = client.patch(f"{ME}/profile", json={}, headers=customer.headers)
    assert res.status_code == 200
    assert res.json()["full_name"] == "Casey Customer"


def test_user_cannot_change_role_or_protected_fields(client, db, customer):
    for payload in (
        {"role": "admin"},
        {"is_active": False},
        {"referral_code": "AAAAAAAA"},
        {"email": "new@example.test"},
        {"id": "00000000-0000-0000-0000-000000000000"},
        {"full_name": "X", "role": "admin"},
    ):
        res = client.patch(f"{ME}/profile", json=payload, headers=customer.headers)
        assert res.status_code == 422, payload
        assert res.json()["error"]["code"] == "validation_error"
    row = db.execute("select role, is_active, email from public.profiles where id = %s", [customer.id]).fetchone()
    assert row == {"role": "customer", "is_active": True, "email": customer.email}


def test_profile_validation(client, customer):
    for payload in ({"full_name": ""}, {"full_name": "x" * 101}, {"language_code": "english!"}, {"language_code": "EN"}):
        assert client.patch(f"{ME}/profile", json=payload, headers=customer.headers).status_code == 422, payload


def test_language_preference(client, customer):
    assert client.get(f"{ME}/language", headers=customer.headers).json() == {"language_code": "en"}
    res = client.put(f"{ME}/language", json={"language_code": "pt-BR"}, headers=customer.headers)
    assert res.status_code == 200
    assert client.get(f"{ME}/language", headers=customer.headers).json() == {"language_code": "pt-BR"}
    assert client.put(f"{ME}/language", json={"language_code": "x"}, headers=customer.headers).status_code == 422
    assert client.put(f"{ME}/language", json={}, headers=customer.headers).status_code == 422


def test_profile_endpoints_require_authentication(client):
    assert client.get(f"{ME}/profile").status_code == 401
    assert client.patch(f"{ME}/profile", json={"full_name": "x"}).status_code == 401
    assert client.put(f"{ME}/language", json={"language_code": "en"}).status_code == 401
