import uuid

from fastapi.testclient import TestClient

from app.main import create_app

C = "/api/v1"
A = "/api/v1/admin"


def register(client, user, token="tok-1", platform="android"):
    return client.post(f"{C}/devices", json={"platform": platform, "push_token": token}, headers=user.headers)


def create_notification(client, admin, title="Hello", body="World"):
    res = client.post(f"{A}/notifications", json={"title": title, "body": body}, headers=admin.headers)
    assert res.status_code == 201, res.text
    return res.json()


# ------------------------------------------------------------------ devices
def test_register_device_is_idempotent_per_token(client, db, customer):
    first = register(client, customer)
    second = register(client, customer)
    assert first.status_code == 201
    assert first.json()["id"] == second.json()["id"]
    assert db.execute("select count(*) as n from public.user_devices").fetchone()["n"] == 1
    assert "push_token" not in first.json()


def test_token_moves_to_the_account_that_registers_it_last(client, db, customer, other_customer):
    register(client, customer, "shared-device")
    register(client, other_customer, "shared-device", platform="ios")
    row = db.execute("select user_id, platform from public.user_devices").fetchone()
    assert (row["user_id"], row["platform"]) == (other_customer.id, "ios")


def test_update_and_remove_device(client, customer, other_customer):
    device = register(client, customer).json()
    res = client.put(f"{C}/devices/{device['id']}", json={"push_token": "tok-2"}, headers=customer.headers)
    assert res.status_code == 200

    # Other users cannot touch it
    assert client.put(f"{C}/devices/{device['id']}", json={"push_token": "evil"}, headers=other_customer.headers).status_code == 404
    assert client.delete(f"{C}/devices/{device['id']}", headers=other_customer.headers).status_code == 404

    register(client, customer, "tok-3")
    clash = client.put(f"{C}/devices/{device['id']}", json={"push_token": "tok-3"}, headers=customer.headers)
    assert clash.status_code == 409 and clash.json()["error"]["code"] == "push_token_in_use"

    assert client.delete(f"{C}/devices/{device['id']}", headers=customer.headers).status_code == 204
    assert client.delete(f"{C}/devices/{device['id']}", headers=customer.headers).status_code == 404


def test_device_validation(client, customer):
    for body in ({}, {"platform": "android"}, {"platform": "symbian", "push_token": "t"},
                 {"platform": "ios", "push_token": ""}, {"platform": "ios", "push_token": "t", "user_id": str(uuid.uuid4())}):
        assert client.post(f"{C}/devices", json=body, headers=customer.headers).status_code == 422, body
    assert client.put(f"{C}/devices/{uuid.uuid4()}", json={"push_token": "t"}, headers=customer.headers).status_code == 404
    assert client.post(f"{C}/devices", json={"platform": "ios", "push_token": "t"}).status_code == 401


# ------------------------------------------------------------------ admin: create / list
def test_admin_creates_and_lists_notifications(client, admin, customer):
    n = create_notification(client, admin, "Big news", "Filters are here")
    assert n["sent_at"] is None
    assert n["created_by"] == str(admin.id)
    assert n["deliveries"] == {"recipients": 0, "pending": 0, "sent": 0, "failed": 0, "read": 0}

    assert client.get(f"{A}/notifications", headers=admin.headers).json()["total"] == 1
    assert client.get(f"{A}/notifications/{n['id']}", headers=admin.headers).json()["title"] == "Big news"
    assert client.get(f"{A}/notifications/{uuid.uuid4()}", headers=admin.headers).status_code == 404
    # An unsent notification is invisible to customers.
    assert client.get(f"{C}/notifications", headers=customer.headers).json()["total"] == 0


def test_notification_validation(client, admin):
    for body in ({}, {"title": "", "body": "x"}, {"title": "t", "body": ""}, {"title": "x" * 201, "body": "b"},
                 {"title": "t", "body": "b", "sent_at": "2030-01-01T00:00:00Z"}):
        assert client.post(f"{A}/notifications", json=body, headers=admin.headers).status_code == 422, body


# ------------------------------------------------------------------ admin: sending
def test_sending_is_refused_when_no_push_provider_is_configured(settings, storage, db, admin, customer):
    db.execute(
        "insert into public.user_devices (user_id, platform, push_token) values (%s, 'android', 'tok')", [customer.id]
    )
    with TestClient(create_app(settings, storage=storage)) as c:  # no push provider
        n = create_notification(c, admin)
        res = c.post(f"{A}/notifications/{n['id']}/send", json={}, headers=admin.headers)
        assert res.status_code == 503
        assert res.json()["error"]["code"] == "push_provider_not_configured"

        assert db.execute("select count(*) as n from public.notification_deliveries").fetchone()["n"] == 0
        assert c.get(f"{A}/notifications/{n['id']}", headers=admin.headers).json()["sent_at"] is None
        assert c.get(f"{C}/notifications", headers=customer.headers).json()["total"] == 0


def test_send_to_everyone_delivers_only_to_devices_that_accepted(client, admin, customer, other_customer, make_user, push):
    make_user("third@example.test")
    register(client, customer, "good-token")
    register(client, other_customer, "bad-token", platform="ios")
    push.fail_tokens.add("bad-token")  # `third` has no device at all
    n = create_notification(client, admin, "Sale", "50% off")

    res = client.post(f"{A}/notifications/{n['id']}/send", json={"audience": {"type": "all"}}, headers=admin.headers)
    assert res.status_code == 200
    body = res.json()
    assert body["recipients"] == 4  # customer, other, third, admin
    assert body["sent"] == 1
    assert body["failed"] == 3

    assert sorted(m.token for m in push.messages) == ["bad-token", "good-token"]
    assert all(m.title == "Sale" and m.body == "50% off" for m in push.messages)

    detail = client.get(f"{A}/notifications/{n['id']}", headers=admin.headers).json()
    assert detail["sent_at"] is not None
    assert detail["deliveries"]["sent"] == 1 and detail["deliveries"]["failed"] == 3 and detail["deliveries"]["pending"] == 0


def test_failed_push_is_recorded_honestly(client, db, admin, customer, other_customer, push):
    register(client, customer, "good-token")
    register(client, other_customer, "bad-token")
    push.fail_tokens.add("bad-token")
    n = create_notification(client, admin)
    client.post(f"{A}/notifications/{n['id']}/send", json={"audience": {"type": "users", "user_ids": [str(customer.id), str(other_customer.id)]}}, headers=admin.headers)
    rows = {r["user_id"]: r for r in db.execute("select user_id, status, error_message, sent_at from public.notification_deliveries")}
    assert rows[customer.id]["status"] == "sent" and rows[customer.id]["sent_at"] is not None
    assert rows[other_customer.id]["status"] == "failed" and rows[other_customer.id]["error_message"] == "invalid token"
    assert rows[other_customer.id]["sent_at"] is None


def test_user_with_one_working_device_counts_as_sent(client, admin, customer, push, db):
    register(client, customer, "dead")
    register(client, customer, "alive")
    push.fail_tokens.add("dead")
    n = create_notification(client, admin)
    client.post(f"{A}/notifications/{n['id']}/send", json={"audience": {"type": "users", "user_ids": [str(customer.id)]}}, headers=admin.headers)
    assert db.execute("select status from public.notification_deliveries").fetchone()["status"] == "sent"


def test_send_to_selected_users_only(client, admin, customer, other_customer, push):
    register(client, customer, "t1")
    register(client, other_customer, "t2")
    n = create_notification(client, admin)
    res = client.post(f"{A}/notifications/{n['id']}/send", json={"audience": {"type": "users", "user_ids": [str(customer.id)]}}, headers=admin.headers)
    assert res.json()["recipients"] == 1
    assert [m.token for m in push.messages] == ["t1"]
    assert client.get(f"{C}/notifications", headers=other_customer.headers).json()["total"] == 0


def test_send_is_one_shot_and_validates_recipients(client, admin, customer, push):
    n = create_notification(client, admin)
    unknown = str(uuid.uuid4())
    res = client.post(f"{A}/notifications/{n['id']}/send", json={"audience": {"type": "users", "user_ids": [unknown]}}, headers=admin.headers)
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "invalid_recipients"
    assert res.json()["error"]["details"] == {"user_ids": [unknown]}

    assert client.post(f"{A}/notifications/{n['id']}/send", json={}, headers=admin.headers).status_code == 200  # body optional = everyone
    again = client.post(f"{A}/notifications/{n['id']}/send", json={}, headers=admin.headers)
    assert again.status_code == 409 and again.json()["error"]["code"] == "already_sent"
    assert client.post(f"{A}/notifications/{uuid.uuid4()}/send", json={}, headers=admin.headers).status_code == 404


def test_disabled_users_do_not_receive_notifications(client, db, admin, customer, push):
    register(client, customer, "t1")
    db.execute("update public.profiles set is_active = false where id = %s", [customer.id])
    n = create_notification(client, admin)
    res = client.post(f"{A}/notifications/{n['id']}/send", json={}, headers=admin.headers)
    assert res.json()["recipients"] == 1  # only the admin
    assert push.messages == []


def test_audience_validation(client, admin):
    n = create_notification(client, admin)
    for audience in ({"type": "users"}, {"type": "all", "user_ids": [str(uuid.uuid4())]}, {"type": "everyone"},
                     {"type": "users", "user_ids": ["nope"]}):
        res = client.post(f"{A}/notifications/{n['id']}/send", json={"audience": audience}, headers=admin.headers)
        assert res.status_code == 422, audience


# ------------------------------------------------------------------ customer inbox
def test_inbox_read_state_and_privacy(client, admin, customer, other_customer, push):
    n1 = create_notification(client, admin, "First", "one")
    client.post(f"{A}/notifications/{n1['id']}/send", json={"audience": {"type": "users", "user_ids": [str(customer.id)]}}, headers=admin.headers)
    n2 = create_notification(client, admin, "Second", "two")
    client.post(f"{A}/notifications/{n2['id']}/send", json={"audience": {"type": "users", "user_ids": [str(customer.id), str(other_customer.id)]}}, headers=admin.headers)

    inbox = client.get(f"{C}/notifications", headers=customer.headers).json()
    assert inbox["total"] == 2 and inbox["unread_count"] == 2
    assert [i["title"] for i in inbox["items"]] == ["Second", "First"]  # newest first
    assert all(i["is_read"] is False and i["read_at"] is None for i in inbox["items"])
    assert client.get(f"{C}/notifications", headers=other_customer.headers).json()["total"] == 1

    assert client.post(f"{C}/notifications/{n1['id']}/read", headers=customer.headers).status_code == 204
    assert client.post(f"{C}/notifications/{n1['id']}/read", headers=customer.headers).status_code == 204  # idempotent

    after = client.get(f"{C}/notifications", headers=customer.headers).json()
    assert after["unread_count"] == 1
    by_title = {i["title"]: i for i in after["items"]}
    assert by_title["First"]["is_read"] is True and by_title["First"]["read_at"] is not None
    assert by_title["Second"]["is_read"] is False
    unread = client.get(f"{C}/notifications", params={"unread_only": "true"}, headers=customer.headers).json()
    assert [i["title"] for i in unread["items"]] == ["Second"]
    assert client.get(f"{A}/notifications/{n1['id']}", headers=admin.headers).json()["deliveries"]["read"] == 1

    # other users' state is untouched, and they cannot mark notifications that were not sent to them
    assert client.get(f"{C}/notifications", headers=other_customer.headers).json()["unread_count"] == 1
    assert client.post(f"{C}/notifications/{n1['id']}/read", headers=other_customer.headers).status_code == 404
    assert client.post(f"{C}/notifications/{uuid.uuid4()}/read", headers=customer.headers).status_code == 404


def test_inbox_requires_authentication_and_validates_input(client, customer):
    assert client.get(f"{C}/notifications").status_code == 401
    assert client.post(f"{C}/notifications/{uuid.uuid4()}/read").status_code == 401
    assert client.get(f"{C}/notifications", params={"page": 0}, headers=customer.headers).status_code == 422
    assert client.post(f"{C}/notifications/not-a-uuid/read", headers=customer.headers).status_code == 422


def test_dispatch_carries_the_notification_id_and_removes_dead_tokens(client, db, admin, customer, push):
    from app.integrations.push import TOKEN_INVALID, PushResult

    register(client, customer, "dead-token")
    register(client, customer, "live-token", platform="ios")
    original = push.send

    def send(messages):
        results = original(messages)
        return [PushResult(r.token, False, TOKEN_INVALID) if r.token == "dead-token" else r for r in results]

    push.send = send
    n = create_notification(client, admin)
    res = client.post(f"{A}/notifications/{n['id']}/send", json={"audience": {"type": "all"}}, headers=admin.headers)
    assert res.status_code == 200
    assert all(m.data == {"notification_id": n["id"], "type": "notification"} for m in push.messages)
    remaining = [r["push_token"] for r in db.execute("select push_token from public.user_devices").fetchall()]
    assert remaining == ["live-token"]
