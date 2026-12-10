import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.core.error_handlers import register_error_handlers
from app.core.exceptions import ForbiddenError, NotFoundError
from app.main import app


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
