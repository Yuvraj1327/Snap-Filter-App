from fastapi import APIRouter

from app.api.deps import AdminAccountServiceDep, AdminDep
from app.schemas.admin_extra import (
    AdminPreferences,
    AdminPreferencesUpdate,
    AdminProfileOut,
    AdminProfileUpdate,
    AvatarUploadRequest,
)
from app.schemas.catalog import UploadUrlOut

router = APIRouter(prefix="/me", tags=["admin: my account"])


@router.get("/profile", response_model=AdminProfileOut, summary="My admin profile")
def get_profile(admin: AdminDep, service: AdminAccountServiceDep):
    return service.profile(admin)


@router.patch(
    "/profile",
    response_model=AdminProfileOut,
    summary="Edit my display name / profile picture",
    description="Email and password are changed through Supabase Auth, not here.",
)
def update_profile(body: AdminProfileUpdate, admin: AdminDep, service: AdminAccountServiceDep):
    return service.update_profile(admin, body)


@router.post("/avatar-upload", response_model=UploadUrlOut, summary="Signed URL to upload my profile picture")
def avatar_upload(body: AvatarUploadRequest, admin: AdminDep, service: AdminAccountServiceDep):
    return service.create_avatar_upload(admin, body)


@router.get("/preferences", response_model=AdminPreferences, summary="My theme and notification preferences")
def get_preferences(admin: AdminDep, service: AdminAccountServiceDep):
    return service.preferences(admin)


@router.put("/preferences", response_model=AdminPreferences, summary="Save my preferences")
def save_preferences(body: AdminPreferencesUpdate, admin: AdminDep, service: AdminAccountServiceDep):
    return service.update_preferences(admin, body)
