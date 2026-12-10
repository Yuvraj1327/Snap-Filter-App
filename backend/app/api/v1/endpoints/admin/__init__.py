"""Admin-only API. Authorization is enforced ONCE, on the parent router, so a new
admin endpoint cannot be added without it:

    APIRouter(prefix="/admin", dependencies=[Depends(require_admin)])

`require_admin` verifies the token, loads the caller's profile from the database
and rejects anyone whose role is not `admin` (or whose account is disabled).
"""

from fastapi import APIRouter, Depends

from app.api.deps import require_admin
from app.api.v1.endpoints.admin import catalog, notifications, reports, subscriptions, users

router = APIRouter(
    prefix="/admin",
    dependencies=[Depends(require_admin)],
    responses={401: {"description": "Missing or invalid token"}, 403: {"description": "Admin role required"}},
)
router.include_router(catalog.router)
router.include_router(users.router)
router.include_router(subscriptions.router)
router.include_router(notifications.router)
router.include_router(reports.router)
