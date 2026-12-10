from fastapi import APIRouter

from app.api.deps import CurrentUserDep, UsageServiceDep
from app.schemas.usage import UsageEventCreate, UsageEventOut

router = APIRouter(prefix="/usage", tags=["usage"])


@router.post(
    "/events",
    response_model=UsageEventOut,
    status_code=201,
    summary="Record a usage event for the signed-in user",
    description="Feeds the admin usage reports. Allowed `event_type` values: app_open, first_open, "
    "filter_viewed, filter_applied, photo_captured. The user is taken from the token.",
)
def record_event(body: UsageEventCreate, user: CurrentUserDep, service: UsageServiceDep) -> UsageEventOut:
    return service.record(user, body)
