from fastapi import APIRouter, Response

from app.api.deps import AdminDep, AppConfigServiceDep
from app.schemas.app_config import (
    AppSettingsOut,
    AppSettingsUpdate,
    LanguageCreate,
    LanguageOut,
    LanguageUpdate,
    LogoUploadRequest,
)
from app.schemas.catalog import UploadUrlOut

router = APIRouter(tags=["admin: app configuration"])


@router.get("/app-settings", response_model=AppSettingsOut, summary="Application settings")
def get_settings(service: AppConfigServiceDep):
    return service.get_settings()


@router.patch(
    "/app-settings",
    response_model=AppSettingsOut,
    summary="Update application settings (name, links, maintenance mode, version policy)",
)
def update_settings(body: AppSettingsUpdate, admin: AdminDep, service: AppConfigServiceDep):
    return service.update_settings(admin, body)


@router.post(
    "/app-settings/logo-upload",
    response_model=UploadUrlOut,
    summary="Get a signed URL to upload the app logo",
    description="Upload to `upload_url`, then PATCH the settings with `logo_path` set to the returned `path`.",
)
def logo_upload(body: LogoUploadRequest, service: AppConfigServiceDep):
    return service.create_logo_upload(body)


@router.get("/languages", response_model=list[LanguageOut], summary="All app languages")
def list_languages(service: AppConfigServiceDep):
    return service.list_languages()


@router.post("/languages", response_model=LanguageOut, status_code=201, summary="Add a language")
def create_language(body: LanguageCreate, service: AppConfigServiceDep):
    return service.create_language(body)


@router.patch("/languages/{code}", response_model=LanguageOut, summary="Edit or enable/disable a language")
def update_language(code: str, body: LanguageUpdate, service: AppConfigServiceDep):
    return service.update_language(code, body)


@router.post("/languages/{code}/default", response_model=LanguageOut, summary="Make this the default language")
def default_language(code: str, service: AppConfigServiceDep):
    return service.set_default_language(code)


@router.delete(
    "/languages/{code}",
    status_code=204,
    summary="Remove a language from the picker",
    responses={409: {"description": "The default language cannot be deleted"}},
)
def delete_language(code: str, service: AppConfigServiceDep) -> Response:
    service.delete_language(code)
    return Response(status_code=204)
