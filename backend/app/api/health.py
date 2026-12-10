"""Unversioned probes for local development and deployment checks."""

from typing import Any

from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse

router = APIRouter(tags=["health"])


@router.get("/health", summary="Liveness probe")
def health() -> dict[str, str]:
    return {"status": "ok"}


@router.get("/health/ready", summary="Readiness probe (checks the database connection)")
def ready(request: Request) -> JSONResponse:
    checks: dict[str, Any] = {}
    pool = getattr(request.app.state, "pool", None)
    if pool is None:
        checks["database"] = "not_configured"
    else:
        try:
            with pool.connection(timeout=3) as conn:
                conn.execute("select 1")
            checks["database"] = "ok"
        except Exception:  # noqa: BLE001 - readiness must never raise
            checks["database"] = "unavailable"
    checks["auth"] = "ok" if request.app.state.token_verifier.configured else "not_configured"
    checks["storage"] = (
        "not_configured" if type(request.app.state.storage).__name__ == "UnconfiguredStorage" else "ok"
    )
    ready_ = checks["database"] == "ok" and checks["auth"] == "ok"
    return JSONResponse(status_code=200 if ready_ else 503, content={"status": "ready" if ready_ else "not_ready", "checks": checks})
