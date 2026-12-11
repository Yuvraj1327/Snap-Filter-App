from fastapi import APIRouter, Response

from app.api.deps import AppConfigServiceDep
from app.schemas.app_config import PublicConfig

router = APIRouter(prefix="/app", tags=["app"])


@router.get(
    "/config",
    response_model=PublicConfig,
    summary="Public app configuration (no sign-in needed)",
    description="Maintenance mode, version policy, support links and the active languages. "
    "Only fields meant for the customer app are returned.",
)
def public_config(service: AppConfigServiceDep, response: Response) -> PublicConfig:
    response.headers["Cache-Control"] = "public, max-age=60"
    return service.public_config()
