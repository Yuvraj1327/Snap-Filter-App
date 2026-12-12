import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.core.error_handlers import register_error_handlers
from app.core.exceptions import ForbiddenError, NotFoundError
from app.main import app, create_app


@pytest.fixture
def client() -> TestClient:
    return TestClient(app)


def test_health(client: TestClient) -> None:
    res = client.get("/health")
    assert res.status_code == 200
    assert res.json() == {"status": "ok"}


def test_unknown_route_uses_error_envelope(client: TestClient) -> None:
    res = client.get("/api/v1/nope")
    assert res.status_code == 404
    assert res.json() == {
        "error": {"code": "not_found", "message": "Not Found", "details": None}
    }


def test_cors_allows_configured_origin(client: TestClient) -> None:
    res = client.get("/health", headers={"Origin": "http://localhost:5173"})
    assert res.headers["access-control-allow-origin"] == "http://localhost:5173"


def test_cors_rejects_other_origin(client: TestClient) -> None:
    res = client.get("/health", headers={"Origin": "http://evil.example"})
    assert "access-control-allow-origin" not in res.headers


def _preflight(client: TestClient, origin: str):
    return client.options(
        "/api/v1/auth/permissions",
        headers={"Origin": origin, "Access-Control-Request-Method": "GET", "Access-Control-Request-Headers": "authorization"},
    )


def test_cors_in_development_accepts_localhost_on_any_port(client: TestClient) -> None:
    # `flutter run -d chrome` serves the app on a random port.
    for origin in ("http://localhost:54894", "http://localhost:5173", "http://127.0.0.1:3000", "http://localhost", "http://[::1]:8080"):
        res = _preflight(client, origin)
        assert res.status_code == 200, origin
        assert res.headers["access-control-allow-origin"] == origin


def test_cors_local_rule_does_not_match_lookalike_or_remote_origins(client: TestClient) -> None:
    for origin in (
        "http://localhost.evil.example",
        "http://evil.example:5173",
        "http://localhost:abc",
        "http://localhost:123456",
        "https://localhost.evil.example:3000",
        "http://notlocalhost:3000",
        "http://127.0.0.1.evil.example",
        "ftp://localhost:3000",
    ):
        res = _preflight(client, origin)
        assert "access-control-allow-origin" not in res.headers, origin


def test_cors_local_rule_is_off_in_production_and_can_be_switched_off(settings, storage, push, db) -> None:
    prod = settings.model_copy(
        update={
            "app_env": "prod",
            "supabase_url": "https://abc.supabase.co",
            "cors_origins": "https://admin.example.test",
            "debug": False,
        }
    )
    assert prod.cors_origin_regex is None
    off = settings.model_copy(update={"cors_allow_local_dev_origins": False})
    assert off.cors_origin_regex is None
    assert settings.cors_origin_regex is not None
    with TestClient(create_app(off, storage=storage, push_provider=push)) as c:
        assert "access-control-allow-origin" not in _preflight(c, "http://localhost:54894").headers
        assert _preflight(c, "http://localhost:5173").headers["access-control-allow-origin"] == "http://localhost:5173"
    with TestClient(create_app(prod, storage=storage, push_provider=push)) as c:
        assert "access-control-allow-origin" not in _preflight(c, "http://localhost:54894").headers
        assert _preflight(c, "https://admin.example.test").headers["access-control-allow-origin"] == "https://admin.example.test"


def test_error_handlers_cover_app_validation_and_unhandled_errors() -> None:
    probe = FastAPI()
    register_error_handlers(probe)

    @probe.get("/missing")
    def missing() -> None:
        raise NotFoundError("Filter not found.")

    @probe.get("/forbidden")
    def forbidden() -> None:
        raise ForbiddenError()

    @probe.get("/typed/{n}")
    def typed(n: int) -> int:
        return n

    @probe.get("/boom")
    def boom() -> None:
        raise RuntimeError("secret internals")

    c = TestClient(probe, raise_server_exceptions=False)

    res = c.get("/missing")
    assert res.status_code == 404
    assert res.json()["error"]["code"] == "not_found"
    assert res.json()["error"]["message"] == "Filter not found."

    assert c.get("/forbidden").json()["error"]["code"] == "forbidden"

    res = c.get("/typed/abc")
    assert res.status_code == 422
    assert res.json()["error"]["code"] == "validation_error"
    assert isinstance(res.json()["error"]["details"], list)

    res = c.get("/boom")
    assert res.status_code == 500
    assert res.json()["error"]["code"] == "internal_error"
    assert "secret internals" not in res.text
