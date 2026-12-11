"""Application settings, version policy, languages and the public config the customer app reads."""

import logging
import re
import uuid
from pathlib import Path

from psycopg import Connection

from app.config import Settings
from app.core.exceptions import AppError, ConflictError, NotFoundError, UnprocessableError
from app.integrations.storage import StorageClient
from app.models.user import CurrentUser
from app.repositories.app_config import AppSettingsRepository, LanguageRepository
from app.repositories.base import Row
from app.schemas.app_config import (
    AppSettingsOut,
    AppSettingsUpdate,
    LanguageCreate,
    LanguageOut,
    LanguageUpdate,
    LogoUploadRequest,
    PlatformVersions,
    PublicConfig,
    PublicLanguage,
    version_tuple,
)
from app.schemas.catalog import UploadUrlOut

logger = logging.getLogger(__name__)
_FILE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,200}$")


def safe_filename(filename: str) -> str:
    name = re.sub(r"[^A-Za-z0-9._-]", "_", Path(filename).name).lstrip(".-_")
    if not name or len(name) > 100:
        raise UnprocessableError("Invalid file name.", code="invalid_filename")
    return name


class AppConfigService:
    def __init__(self, conn: Connection[Row], storage: StorageClient, settings: Settings) -> None:
        self.settings_repo = AppSettingsRepository(conn)
        self.languages = LanguageRepository(conn)
        self.storage = storage
        self.settings = settings

    # ------------------------------------------------------------ settings
    def _logo_url(self, path: str | None) -> str | None:
        if not path:
            return None
        try:
            return self.storage.sign_download(
                self.settings.supabase_bucket_app_branding, path, self.settings.signed_url_ttl_seconds
            )
        except AppError as exc:  # the settings page must still load if storage is down
            logger.warning("Could not sign the logo URL: %s", exc.code)
            return None

    def get_settings(self) -> AppSettingsOut:
        row = self.settings_repo.get()
        return AppSettingsOut(**row, logo_url=self._logo_url(row["logo_path"]))

    def update_settings(self, admin: CurrentUser, body: AppSettingsUpdate) -> AppSettingsOut:
        current = self.settings_repo.get()
        values = body.model_dump(exclude_unset=True)
        for required in ("app_name", "maintenance_mode", "force_update"):
            if required in values and values[required] is None:
                values.pop(required)

        merged = {**current, **values}
        for platform in ("android", "ios"):
            low, high = merged[f"min_supported_version_{platform}"], merged[f"latest_version_{platform}"]
            if low and high and version_tuple(low) > version_tuple(high):
                raise UnprocessableError(
                    f"The {platform} minimum supported version cannot be above the latest version.",
                    code="invalid_version_range",
                )
        if merged["force_update"] and not (merged["latest_version_android"] or merged["latest_version_ios"]):
            raise UnprocessableError(
                "Set the latest version of at least one platform before forcing an update.",
                code="force_update_needs_version",
            )

        new_logo = values.get("logo_path")
        if "logo_path" in values and new_logo is not None and new_logo != current["logo_path"]:
            self._validate_logo(new_logo)
        if not values:
            return self.get_settings()

        self.settings_repo.update(values, admin.id)
        if "logo_path" in values and current["logo_path"] and values["logo_path"] != current["logo_path"]:
            self._remove_quietly(current["logo_path"])
        return self.get_settings()

    def _validate_logo(self, path: str) -> None:
        if not _FILE_RE.match(path) or not self.storage.exists(self.settings.supabase_bucket_app_branding, path):
            raise UnprocessableError("No uploaded logo found at this path. Upload it first.", code="asset_not_uploaded")

    def _remove_quietly(self, path: str) -> None:
        try:
            self.storage.remove(self.settings.supabase_bucket_app_branding, [path])
        except AppError as exc:
            logger.warning("Could not remove the old logo: %s", exc.code)

    def create_logo_upload(self, body: LogoUploadRequest) -> UploadUrlOut:
        bucket = self.settings.supabase_bucket_app_branding
        path = f"logo-{uuid.uuid4().hex[:8]}-{safe_filename(body.filename)}"
        signed = self.storage.create_upload_url(bucket, path)
        return UploadUrlOut(bucket=bucket, path=path, upload_url=signed.upload_url, token=signed.token)

    # ------------------------------------------------------------ languages
    def list_languages(self) -> list[LanguageOut]:
        return [LanguageOut(**r) for r in self.languages.list_all()]

    def _language(self, code: str) -> LanguageOut:
        row = self.languages.get(code)
        if row is None:
            raise NotFoundError("Language not found.", code="language_not_found")
        return LanguageOut(**row)

    def create_language(self, body: LanguageCreate) -> LanguageOut:
        if self.languages.get(body.code) is not None:
            raise ConflictError("This language already exists.", code="language_exists")
        self.languages.create(body.code, body.name, body.native_name, body.sort_order)
        return self._language(body.code)

    def update_language(self, code: str, body: LanguageUpdate) -> LanguageOut:
        language = self._language(code)
        values = body.model_dump(exclude_unset=True)
        for required in ("name", "sort_order", "is_active"):
            if required in values and values[required] is None:
                values.pop(required)
        if values.get("is_active") is False and language.is_default:
            raise ConflictError(
                "Choose another default language before disabling this one.", code="language_is_default"
            )
        self.languages.update(code, values)
        return self._language(code)

    def set_default_language(self, code: str) -> LanguageOut:
        language = self._language(code)
        if not language.is_active:
            raise UnprocessableError("Enable the language before making it the default.", code="language_inactive")
        self.languages.make_default(code)
        return self._language(code)

    def delete_language(self, code: str) -> None:
        language = self._language(code)
        if language.is_default:
            raise ConflictError("The default language cannot be deleted.", code="language_is_default")
        # Users keep their stored preference; deleting only removes it from the picker.
        self.languages.delete(code)

    # ------------------------------------------------------------ public
    def public_config(self) -> PublicConfig:
        s = self.settings_repo.get()
        return PublicConfig(
            app_name=s["app_name"],
            logo_url=self._logo_url(s["logo_path"]),
            support_email=s["support_email"],
            links={
                "website": s["website_url"],
                "facebook": s["facebook_url"],
                "instagram": s["instagram_url"],
                "twitter": s["twitter_url"],
                "youtube": s["youtube_url"],
                "terms": s["terms_url"],
                "privacy": s["privacy_url"],
            },  # fmt: skip
            maintenance={"enabled": s["maintenance_mode"], "message": s["maintenance_message"]},
            force_update=s["force_update"],
            update_message=s["update_message"],
            android=PlatformVersions(
                min_supported=s["min_supported_version_android"],
                latest=s["latest_version_android"],
                store_url=s["store_url_android"],
            ),
            ios=PlatformVersions(
                min_supported=s["min_supported_version_ios"],
                latest=s["latest_version_ios"],
                store_url=s["store_url_ios"],
            ),
            languages=[PublicLanguage(**r) for r in self.languages.list_active()],
        )
