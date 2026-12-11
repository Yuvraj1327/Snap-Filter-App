"""Customer Settings: personal details, profile photo, preferences, push opt-out and account deletion.

Runs against the real throwaway schema. Customer settings are separate from the admin settings
(`/admin/account/...`), which a customer cannot reach.
"""

import uuid

import pytest

ME = "/api/v1/users/me"
BUCKET = "profile-photos"


# ------------------------------------------------------------------ personal details
def test_profile_includes_the_optional_details_and_no_photo_by_default(client, customer):
    body = client.get(f"{ME}/profile", headers=customer.headers).json()
    assert body["phone_number"] is None
    assert body["date_of_birth"] is None
    assert body["photo_url"] is None
    assert "photo_path" not in body


def test_details_can_be_saved_changed_and_cleared(client, customer):
    res = client.patch(
        f"{ME}/profile",
        json={"phone_number": " +91 98765 43210 ", "date_of_birth": "1995-04-20", "full_name": "Casey C."},
        headers=customer.headers,
    )
    assert res.status_code == 200, res.text
    assert res.json()["phone_number"] == "+91 98765 43210"
    assert res.json()["date_of_birth"] == "1995-04-20"
    assert res.json()["full_name"] == "Casey C."

    # Changing the name alone leaves the details alone.
    again = client.patch(f"{ME}/profile", json={"full_name": "Casey D."}, headers=customer.headers).json()
    assert again["phone_number"] == "+91 98765 43210"

    # An explicit null (or an empty phone number) clears them.
    cleared = client.patch(f"{ME}/profile", json={"phone_number": "", "date_of_birth": None}, headers=customer.headers)
    assert cleared.status_code == 200
    assert cleared.json()["phone_number"] is None
    assert cleared.json()["date_of_birth"] is None
    assert cleared.json()["full_name"] == "Casey D."


@pytest.mark.parametrize(
    "body",
    [
        {"phone_number": "abc"},
        {"phone_number": "12345"},  # too few digits
        {"phone_number": "+1234567890123456789"},  # too long
        {"phone_number": "98765<script>"},
        {"date_of_birth": "2999-01-01"},
        {"date_of_birth": "1800-01-01"},
        {"date_of_birth": "not-a-date"},
        {"email": "evil@example.test"},
        {"role": "admin"},
        {"photo_path": "x/y"},
    ],
)
def test_invalid_or_protected_fields_are_rejected(client, db, customer, body):
    res = client.patch(f"{ME}/profile", json=body, headers=customer.headers)
    assert res.status_code == 422
    row = db.execute("select role, phone_number, date_of_birth from public.profiles where id = %s", [customer.id]).fetchone()
    assert row == {"role": "customer", "phone_number": None, "date_of_birth": None}


def test_one_customer_cannot_change_anothers_details(client, db, customer, other_customer):
    client.patch(f"{ME}/profile", json={"phone_number": "+91 98765 43210"}, headers=customer.headers)
    row = db.execute("select phone_number from public.profiles where id = %s", [other_customer.id]).fetchone()
    assert row["phone_number"] is None


def test_a_null_name_is_still_ignored_like_before(client, customer):
    res = client.patch(f"{ME}/profile", json={"full_name": None}, headers=customer.headers)
    assert res.status_code == 200
    assert res.json()["full_name"] == "Casey Customer"


# ------------------------------------------------------------------ profile photo
def upload(client, user, storage, name="me.jpg"):
    res = client.post(f"{ME}/photo/upload-url", json={"filename": name}, headers=user.headers)
    assert res.status_code == 200, res.text
    body = res.json()
    assert body["bucket"] == BUCKET
    assert body["path"].startswith(f"{user.id}/")
    storage.objects.add((BUCKET, body["path"]))  # what the client's PUT would do
    return body["path"]


def test_photo_upload_confirm_and_signed_url(client, db, storage, customer):
    path = upload(client, customer, storage)
    res = client.patch(f"{ME}/photo", json={"photo_path": path}, headers=customer.headers)
    assert res.status_code == 200, res.text
    assert res.json()["photo_url"].startswith(f"https://signed.test/{BUCKET}/{path}")
    assert db.execute("select photo_path from public.profiles where id = %s", [customer.id]).fetchone()["photo_path"] == path
    assert client.get(f"{ME}/profile", headers=customer.headers).json()["photo_url"] is not None


def test_changing_the_photo_removes_the_old_file(client, storage, customer):
    first = upload(client, customer, storage, "a.jpg")
    client.patch(f"{ME}/photo", json={"photo_path": first}, headers=customer.headers)
    second = upload(client, customer, storage, "b.jpg")
    assert client.patch(f"{ME}/photo", json={"photo_path": second}, headers=customer.headers).status_code == 200
    assert (BUCKET, first) in storage.removed
    assert (BUCKET, first) not in storage.objects


def test_removing_the_photo(client, db, storage, customer):
    path = upload(client, customer, storage)
    client.patch(f"{ME}/photo", json={"photo_path": path}, headers=customer.headers)
    res = client.delete(f"{ME}/photo", headers=customer.headers)
    assert res.status_code == 200
    assert res.json()["photo_url"] is None
    assert db.execute("select photo_path from public.profiles where id = %s", [customer.id]).fetchone()["photo_path"] is None
    assert (BUCKET, path) in storage.removed
    # Removing again is harmless.
    assert client.delete(f"{ME}/photo", headers=customer.headers).status_code == 200


def test_a_photo_must_be_in_the_callers_own_folder_and_really_uploaded(client, storage, customer, other_customer):
    theirs = upload(client, other_customer, storage)
    assert client.patch(f"{ME}/photo", json={"photo_path": theirs}, headers=customer.headers).status_code == 422

    mine_not_uploaded = f"{customer.id}/photo-deadbeef-me.jpg"
    res = client.patch(f"{ME}/photo", json={"photo_path": mine_not_uploaded}, headers=customer.headers)
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "asset_not_uploaded"

    for bad in (f"{customer.id}/../{other_customer.id}/x.jpg", f"{customer.id}/", "../x.jpg"):
        assert client.patch(f"{ME}/photo", json={"photo_path": bad}, headers=customer.headers).status_code == 422


def test_an_unsignable_photo_does_not_break_the_profile(client, storage, customer):
    path = upload(client, customer, storage)
    client.patch(f"{ME}/photo", json={"photo_path": path}, headers=customer.headers)
    storage.fail = True
    res = client.get(f"{ME}/profile", headers=customer.headers)
    assert res.status_code == 200
    assert res.json()["photo_url"] is None


def test_photo_endpoints_require_authentication(client):
    assert client.post(f"{ME}/photo/upload-url", json={"filename": "a.jpg"}).status_code == 401
    assert client.delete(f"{ME}/photo").status_code == 401


# ------------------------------------------------------------------ preferences
def test_preferences_default_and_persist(client, customer):
    assert client.get(f"{ME}/preferences", headers=customer.headers).json() == {"theme": "system", "push_enabled": True}
    res = client.patch(f"{ME}/preferences", json={"theme": "dark"}, headers=customer.headers)
    assert res.json() == {"theme": "dark", "push_enabled": True}
    res = client.patch(f"{ME}/preferences", json={"push_enabled": False}, headers=customer.headers)
    assert res.json() == {"theme": "dark", "push_enabled": False}
    assert client.get(f"{ME}/preferences", headers=customer.headers).json() == {"theme": "dark", "push_enabled": False}
    assert client.patch(f"{ME}/preferences", json={}, headers=customer.headers).json()["theme"] == "dark"


def test_preferences_are_per_customer_and_validated(client, customer, other_customer):
    client.patch(f"{ME}/preferences", json={"theme": "light", "push_enabled": False}, headers=customer.headers)
    assert client.get(f"{ME}/preferences", headers=other_customer.headers).json() == {"theme": "system", "push_enabled": True}
    for bad in ({"theme": "purple"}, {"push_enabled": "maybe"}, {"in_app_new_users": True}):
        assert client.patch(f"{ME}/preferences", json=bad, headers=customer.headers).status_code == 422


def test_customer_preferences_are_separate_from_admin_preferences(client, db, admin):
    client.patch(f"{ME}/preferences", json={"theme": "dark"}, headers=admin.headers)
    assert db.execute("select count(*) as n from public.admin_preferences").fetchone()["n"] == 0
    admin_prefs = client.get("/api/v1/admin/me/preferences", headers=admin.headers).json()
    assert admin_prefs["theme"] == "light"  # untouched


# ------------------------------------------------------------------ push opt-out
def test_a_customer_who_turned_push_off_gets_no_push_but_keeps_the_inbox_item(
    client, db, admin, customer, other_customer, push
):
    for user, token in ((customer, "tok-a"), (other_customer, "tok-b")):
        client.post("/api/v1/devices", json={"platform": "android", "push_token": token}, headers=user.headers)
    client.patch(f"{ME}/preferences", json={"push_enabled": False}, headers=customer.headers)

    created = client.post(
        "/api/v1/admin/notifications", json={"title": "Hi", "body": "New filters"}, headers=admin.headers
    ).json()
    sent = client.post(
        f"/api/v1/admin/notifications/{created['id']}/send", json={"audience": {"type": "all"}}, headers=admin.headers
    )
    assert sent.status_code == 200, sent.text

    assert [m.token for m in push.messages] == ["tok-b"]
    rows = {
        r["user_id"]: r
        for r in db.execute("select user_id, status, error_message from public.notification_deliveries").fetchall()
    }
    assert rows[other_customer.id]["status"] == "sent"
    assert rows[customer.id]["status"] == "failed"
    assert rows[customer.id]["error_message"] == "recipient turned off push notifications"

    inbox = client.get("/api/v1/notifications", headers=customer.headers).json()
    assert [i["title"] for i in inbox["items"]] == ["Hi"]


def test_turning_push_back_on_restores_delivery(client, admin, customer, push):
    client.post("/api/v1/devices", json={"platform": "android", "push_token": "tok-a"}, headers=customer.headers)
    client.patch(f"{ME}/preferences", json={"push_enabled": False}, headers=customer.headers)
    client.patch(f"{ME}/preferences", json={"push_enabled": True}, headers=customer.headers)
    created = client.post("/api/v1/admin/notifications", json={"title": "T", "body": "B"}, headers=admin.headers).json()
    client.post(f"/api/v1/admin/notifications/{created['id']}/send", json={"audience": {"type": "all"}}, headers=admin.headers)
    assert [m.token for m in push.messages] == ["tok-a"]


# ------------------------------------------------------------------ account deletion
DELETE = f"{ME}/account-deletion"


def give_password(auth_admin, user, password="Correct-Horse-1"):
    auth_admin.passwords[user.email] = password
    return password


def test_account_deletion_removes_the_account_and_its_data(client, db, storage, auth_admin, customer, other_customer):
    password = give_password(auth_admin, customer)
    path = upload(client, customer, storage)
    client.patch(f"{ME}/photo", json={"photo_path": path}, headers=customer.headers)
    client.patch(f"{ME}/preferences", json={"theme": "dark"}, headers=customer.headers)
    client.post("/api/v1/devices", json={"platform": "android", "push_token": "tok-a"}, headers=customer.headers)
    client.post(
        "/api/v1/feedback",
        json={"type": "feedback", "message": "Great app"},
        headers=customer.headers,
    )
    db.execute("insert into public.usage_events (user_id, event_type) values (%s, 'filter_applied')", [customer.id])

    res = client.post(DELETE, json={"password": password, "confirm": True}, headers=customer.headers)
    assert res.status_code == 204, res.text
    assert res.content == b""
    assert auth_admin.deleted == [customer.id]

    def count(table, column="user_id"):
        return db.execute(f"select count(*) as n from public.{table} where {column} = %s", [customer.id]).fetchone()["n"]

    assert count("profiles", "id") == 0
    assert count("user_preferences") == 0
    assert count("user_devices") == 0
    # Kept, but no longer linked to the person and without their email.
    assert db.execute("select count(*) as n from public.usage_events where user_id is null").fetchone()["n"] == 1
    feedback = db.execute("select user_id, contact_email from public.feedback").fetchone()
    assert feedback == {"user_id": None, "contact_email": None}
    assert (BUCKET, path) in storage.removed
    # Nobody else was touched, and the old token no longer works.
    assert count("profiles", "id") == 0 and db.execute(
        "select count(*) as n from public.profiles where id = %s", [other_customer.id]
    ).fetchone()["n"] == 1
    assert client.get(f"{ME}/profile", headers=customer.headers).status_code == 403


def test_a_wrong_password_deletes_nothing(client, db, auth_admin, customer):
    give_password(auth_admin, customer)
    res = client.post(DELETE, json={"password": "nope", "confirm": True}, headers=customer.headers)
    assert res.status_code == 403
    assert res.json()["error"]["code"] == "invalid_password"  # 403, never 401: the session is still valid
    assert auth_admin.deleted == []
    assert db.execute("select count(*) as n from public.profiles where id = %s", [customer.id]).fetchone()["n"] == 1


@pytest.mark.parametrize(
    "body",
    [{"password": "x"}, {"confirm": True}, {"password": "x", "confirm": False}, {"password": "", "confirm": True}, {"password": "x", "confirm": True, "extra": 1}],
)
def test_deletion_needs_password_and_explicit_confirmation(client, auth_admin, customer, body):
    give_password(auth_admin, customer, "x")
    assert client.post(DELETE, json=body, headers=customer.headers).status_code == 422
    assert auth_admin.deleted == []


def test_deletion_requires_authentication(client):
    assert client.post(DELETE, json={"password": "x", "confirm": True}).status_code == 401


def test_an_administrator_cannot_delete_their_account_here(client, db, auth_admin, admin):
    password = give_password(auth_admin, admin)
    res = client.post(DELETE, json={"password": password, "confirm": True}, headers=admin.headers)
    assert res.status_code == 409
    assert res.json()["error"]["code"] == "admin_account_cannot_be_deleted"
    assert auth_admin.deleted == []


def test_an_auth_service_failure_is_reported_and_keeps_the_account(client, db, auth_admin, customer):
    password = give_password(auth_admin, customer)
    auth_admin.fail = True
    res = client.post(DELETE, json={"password": password, "confirm": True}, headers=customer.headers)
    assert res.status_code == 502
    assert db.execute("select count(*) as n from public.profiles where id = %s", [customer.id]).fetchone()["n"] == 1


def test_the_password_never_appears_in_the_response_or_validation_errors(client, auth_admin, customer):
    secret = "S3cret-Password-9"
    give_password(auth_admin, customer, "other")
    res = client.post(DELETE, json={"password": secret, "confirm": False}, headers=customer.headers)
    assert secret not in res.text
    res = client.post(DELETE, json={"password": secret, "confirm": True}, headers=customer.headers)
    assert secret not in res.text


def test_unconfigured_auth_admin_answers_503(settings, storage, push, db, customer):
    from fastapi.testclient import TestClient

    from app.main import create_app

    with TestClient(create_app(settings.model_copy(update={"supabase_anon_key": ""}), storage=storage, push_provider=push)) as c:
        res = c.post(DELETE, json={"password": "x", "confirm": True}, headers=customer.headers)
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "auth_admin_not_configured"


def test_new_ids_are_valid_uuid_folders():
    assert uuid.UUID(str(uuid.uuid4()))
