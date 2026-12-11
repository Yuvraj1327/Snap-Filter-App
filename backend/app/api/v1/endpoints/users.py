from fastapi import APIRouter, Response, status

from app.api.deps import CurrentUserDep, UserServiceDep
from app.schemas.catalog import UploadUrlOut
from app.schemas.users import (
    AccountDeletionRequest,
    LanguageOut,
    LanguageUpdate,
    MeOut,
    PhotoPathUpdate,
    PhotoUploadRequest,
    PreferencesOut,
    PreferencesUpdate,
    ProfileOut,
    ProfileUpdate,
)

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
    description=(
        "Editable: `full_name`, `language_code` and the optional `phone_number` / `date_of_birth` "
        "(send null to clear those two). Any other field (e.g. `role`, `email`) is rejected."
    ),
)
def update_profile(body: ProfileUpdate, user: CurrentUserDep, service: UserServiceDep) -> ProfileOut:
    return service.update_profile(user, body)


@router.get("/language", response_model=LanguageOut, summary="Get my language preference")
def get_language(user: CurrentUserDep, service: UserServiceDep) -> LanguageOut:
    return service.get_language(user)


@router.put("/language", response_model=LanguageOut, summary="Set my language preference")
def set_language(body: LanguageUpdate, user: CurrentUserDep, service: UserServiceDep) -> LanguageOut:
    return service.set_language(user, body)


@router.post(
    "/photo/upload-url",
    response_model=UploadUrlOut,
    summary="Get a signed URL to upload my profile photo",
    description="Upload the image (PNG, JPEG or WebP, up to 2 MiB) to the returned URL, then confirm with `PATCH /users/me/photo`.",
)
def create_photo_upload(body: PhotoUploadRequest, user: CurrentUserDep, service: UserServiceDep) -> UploadUrlOut:
    return service.create_photo_upload(user, body)


@router.patch("/photo", response_model=ProfileOut, summary="Use an uploaded image as my profile photo")
def set_photo(body: PhotoPathUpdate, user: CurrentUserDep, service: UserServiceDep) -> ProfileOut:
    return service.set_photo(user, body)


@router.delete("/photo", response_model=ProfileOut, summary="Remove my profile photo")
def remove_photo(user: CurrentUserDep, service: UserServiceDep) -> ProfileOut:
    return service.remove_photo(user)


@router.get("/preferences", response_model=PreferencesOut, summary="Get my app preferences")
def get_preferences(user: CurrentUserDep, service: UserServiceDep) -> PreferencesOut:
    return service.get_preferences(user)


@router.patch("/preferences", response_model=PreferencesOut, summary="Update my app preferences")
def update_preferences(body: PreferencesUpdate, user: CurrentUserDep, service: UserServiceDep) -> PreferencesOut:
    return service.update_preferences(user, body)


@router.post(
    "/account-deletion",
    status_code=status.HTTP_204_NO_CONTENT,
    summary="Permanently delete my account",
    description=(
        "Requires the current password and `confirm: true`. Deletes the account and the data it owns. "
        "Administrators are refused (409). Store billing is not cancelled."
    ),
)
def delete_account(body: AccountDeletionRequest, user: CurrentUserDep, service: UserServiceDep) -> Response:
    service.delete_account(user, body)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
