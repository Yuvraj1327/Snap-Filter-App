"""Aggregates all v1 routers.

Each domain lives in its own module in `app/api/v1/endpoints/`. A future breaking
change adds `app/api/v2/` next to this package.

Customer endpoints require a valid token (`CurrentUserDep`). Everything under
`/admin` additionally requires the admin role, enforced on the admin router itself.
"""

from fastapi import APIRouter

from app.api.v1.endpoints import (
    admin,
    app_config,
    auth,
    categories,
    feedback,
    filters,
    notifications,
    referrals,
    subscriptions,
    usage,
    users,
)

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(users.router)
api_router.include_router(filters.router)
api_router.include_router(categories.router)
api_router.include_router(subscriptions.router)
api_router.include_router(referrals.router)
api_router.include_router(notifications.router)
api_router.include_router(usage.router)
api_router.include_router(app_config.router)
api_router.include_router(feedback.router)
api_router.include_router(admin.router)
