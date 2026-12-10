import uuid

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from tests.conftest import ADMIN_ORIGIN, JWT_SECRET, SUPABASE_URL, make_token


def test_liveness_needs_no_database_or_auth():
    res = TestClient(create_app(Settings(_env_file=None))).get("/health")
    assert res.status_code == 200
    assert res.json() == {"status": "ok"}


def test_readiness_reports_ok_when_dependencies_work(client):
    res = client.get("/health/ready")
    assert res.status_code == 200
    body = res.json()
    assert body["status"] == "ready"
    assert body["checks"]["database"] == "ok"
    assert body["checks"]["auth"] == "ok"


def test_readiness_is_503_without_database():
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=JWT_SECRET)
    with TestClient(create_app(settings)) as c:
        res = c.get("/health/ready")
    assert res.status_code == 503
    assert res.json()["checks"]["database"] == "not_configured"


def test_readiness_is_503_when_database_is_unreachable():
    settings = Settings(
        _env_file=None,
        supabase_url=SUPABASE_URL,
        supabase_jwt_secret=JWT_SECRET,
        supabase_db_url="host=127.0.0.1 port=1 user=x dbname=x",
        db_pool_timeout_seconds=1,
    )
    with TestClient(create_app(settings)) as c:
        res = c.get("/health/ready")
    assert res.status_code == 503
    assert res.json()["checks"]["database"] == "unavailable"


def test_database_endpoints_return_503_envelope_when_database_not_configured():
    settings = Settings(_env_file=None, supabase_url=SUPABASE_URL, supabase_jwt_secret=JWT_SECRET)
    with TestClient(create_app(settings)) as c:
        res = c.get("/api/v1/users/me", headers={"Authorization": f"Bearer {make_token(uuid.uuid4())}"})
    assert res.status_code == 503
    assert res.json()["error"]["code"] == "database_not_configured"


def test_swagger_and_openapi_are_available_with_bearer_auth():
    c = TestClient(create_app(Settings(_env_file=None)))
    assert c.get("/docs").status_code == 200
    schema = c.get("/openapi.json").json()
    assert "HTTPBearer" in schema["components"]["securitySchemes"]
    assert len(schema["paths"]) > 50
    assert "/api/v1/filters" in schema["paths"]


def test_docs_are_disabled_in_production():
    settings = Settings(
        _env_file=None,
        app_env="prod",
        supabase_url="https://abc.supabase.co",
        supabase_db_url="postgresql://db",
        supabase_service_role_key="service-key",
        cors_origins="https://admin.example.test",
    )
    c = TestClient(create_app(settings))
    assert c.get("/docs").status_code == 404
    assert c.get("/openapi.json").status_code == 404
    assert c.get("/health").status_code == 200


def test_cors_allows_admin_panel_origin_and_blocks_others(client):
    ok = client.options(
        "/api/v1/admin/dashboard",
        headers={
            "Origin": ADMIN_ORIGIN,
            "Access-Control-Request-Method": "GET",
            "Access-Control-Request-Headers": "authorization",
        },
    )
    assert ok.status_code == 200
    assert ok.headers["access-control-allow-origin"] == ADMIN_ORIGIN
    assert "authorization" in ok.headers["access-control-allow-headers"].lower()

    bad = client.options(
        "/api/v1/admin/dashboard",
        headers={"Origin": "https://evil.example", "Access-Control-Request-Method": "GET"},
    )
    assert "access-control-allow-origin" not in bad.headers
