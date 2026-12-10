from fastapi import APIRouter

from app.api.deps import CurrentUserDep, UserServiceDep
from app.schemas.users import Permissions, TokenVerification

router = APIRouter(prefix="/auth", tags=["auth"])


@router.get(
    "/verify",
    response_model=TokenVerification,
    summary="Verify the access token",
    description="Succeeds only for a valid, unexpired Supabase token that belongs to an existing, "
    "active account. Sign-up, login and refresh are done against Supabase Auth, not this API.",
)
def verify_token(user: CurrentUserDep, service: UserServiceDep) -> TokenVerification:
    return service.verification(user)


@router.get(
    "/permissions",
    response_model=Permissions,
    summary="Check whether the caller is a customer or an admin",
)
def permissions(user: CurrentUserDep, service: UserServiceDep) -> Permissions:
    return service.permissions(user)
