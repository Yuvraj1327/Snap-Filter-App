"""Centralised error handling: every failure uses the same envelope and leaks nothing."""

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import SecretStr

from app.core.error_handlers import register_error_handlers


def assert_envelope(res, status, code):
    assert res.status_code == status
    body = res.json()
    assert set(body) == {"error"}
    assert set(body["error"]) == {"code", "message", "details"}
    assert body["error"]["code"] == code


def test_unknown_route_and_wrong_method(client, customer):
    assert_envelope(client.get("/api/v1/nope", headers=customer.headers), 404, "not_found")
    assert_envelope(client.delete("/api/v1/users/me", headers=customer.headers), 405, "method_not_allowed")


def test_malformed_json_is_a_validation_error(client, customer):
    res = client.patch(
        "/api/v1/users/me/profile",
        content=b"{not json",
        headers={**customer.headers, "Content-Type": "application/json"},
    )
    assert_envelope(res, 422, "validation_error")


def test_validation_details_name_the_field(client, customer):
    res = client.patch("/api/v1/users/me/profile", json={"language_code": "??"}, headers=customer.headers)
    assert_envelope(res, 422, "validation_error")
    assert res.json()["error"]["details"][0]["loc"][-1] == "language_code"


def test_all_error_responses_share_the_envelope(client, customer):
    assert_envelope(client.get("/api/v1/users/me"), 401, "missing_token")
    assert_envelope(client.get("/api/v1/admin/dashboard", headers=customer.headers), 403, "admin_required")
    assert_envelope(client.get("/api/v1/filters/00000000-0000-0000-0000-000000000000", headers=customer.headers), 404, "filter_not_found")
    assert_envelope(client.get("/api/v1/filters?page=0", headers=customer.headers), 422, "validation_error")


def test_unexpected_errors_do_not_leak_internals(client, customer, monkeypatch):
    from app.services import users as users_module

    def explode(*args, **kwargs):
        raise RuntimeError("secret internal detail: password=hunter2")

    monkeypatch.setattr(users_module.UserService, "get_profile", explode)
    safe = TestClient(client.app, raise_server_exceptions=False)
    res = safe.get("/api/v1/users/me/profile", headers=customer.headers)
    assert_envelope(res, 500, "internal_error")
    assert "hunter2" not in res.text and "RuntimeError" not in res.text


def test_database_constraint_races_become_clean_errors():
    """Safety net: an IntegrityError that slipped past service pre-checks is a 409/422, not a 500."""
    import psycopg

    app = FastAPI()
    register_error_handlers(app)

    @app.get("/unique")
    def unique():
        raise psycopg.errors.UniqueViolation('duplicate key value violates unique constraint "secret_idx"')

    @app.get("/check")
    def check():
        raise psycopg.errors.CheckViolation("new row violates check constraint")

    c = TestClient(app, raise_server_exceptions=False)
    res = c.get("/unique")
    assert_envelope(res, 409, "conflict")
    assert "secret_idx" not in res.text
    assert_envelope(c.get("/check"), 422, "constraint_violation")


@pytest.mark.parametrize("path", ["/api/v1/users/me", "/api/v1/filters"])
def test_database_outage_is_a_503_envelope(settings, path):
    import uuid

    from app.main import create_app
    from tests.conftest import make_token

    broken = settings.model_copy(update={"supabase_db_url": SecretStr("host=127.0.0.1 port=1 user=x dbname=x"), "db_pool_timeout_seconds": 1})
    with TestClient(create_app(broken)) as c:
        res = c.get(path, headers={"Authorization": f"Bearer {make_token(uuid.uuid4())}"})
    assert_envelope(res, 503, "database_unavailable")
