from fastapi import APIRouter

from app.api.deps import CurrentUserDep, UserServiceDep
from app.schemas.users import LanguageOut, LanguageUpdate, MeOut, ProfileOut, ProfileUpdate

router = APIRouter(prefix="/users/me", tags=["users"])


@router.get("", response_model=MeOut, summary="Current authenticated account")
def get_me(user: CurrentUserDep, service: UserServiceDep) -> MeOut:
    return service.me(user)


@router.get("/profile", response_model=ProfileOut, summary="Get my profile")
def get_profile(user: CurrentUserDep, service: UserServiceDep) -> ProfileOut:
    return service.get_profile(user)


@router.patch(
    "/profile",
    response_model=ProfileOut,
    summary="Update my profile",
    description="Only `full_name` and `language_code` can be changed. Any other field (e.g. `role`) is rejected.",
)
def update_profile(body: ProfileUpdate, user: CurrentUserDep, service: UserServiceDep) -> ProfileOut:
    return service.update_profile(user, body)


@router.get("/language", response_model=LanguageOut, summary="Get my language preference")
def get_language(user: CurrentUserDep, service: UserServiceDep) -> LanguageOut:
    return service.get_language(user)


@router.put("/language", response_model=LanguageOut, summary="Set my language preference")
def set_language(body: LanguageUpdate, user: CurrentUserDep, service: UserServiceDep) -> LanguageOut:
    return service.set_language(user, body)
