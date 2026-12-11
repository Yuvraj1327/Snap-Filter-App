"""Application settings, version policy and language schemas (admin + public)."""

import re
from datetime import datetime
from typing import Annotated
from uuid import UUID

from pydantic import AfterValidator, BaseModel, ConfigDict, Field, StringConstraints, model_validator

from app.schemas.common import LanguageCode, ShortName

# Mirror the app_settings_* DB constraints so problems surface as clean 422s.
_URL_RE = re.compile(r"^https?://[^\s]+$")
_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_VERSION_RE = re.compile(r"^\d{1,4}\.\d{1,4}\.\d{1,4}$")


def _blank_to_none(value: str | None) -> str | None:
    return None if value is None or not value.strip() else value.strip()


def _check(pattern: re.Pattern[str], message: str):
    def validator(value: str | None) -> str | None:
        value = _blank_to_none(value)
        if value is not None and not pattern.match(value):
            raise ValueError(message)
        return value

    return validator


OptionalUrl = Annotated[
    str | None, StringConstraints(max_length=500), AfterValidator(_check(_URL_RE, "Enter a full http(s) URL."))
]
OptionalEmail = Annotated[
    str | None, StringConstraints(max_length=254), AfterValidator(_check(_EMAIL_RE, "Enter a valid email address."))
]
OptionalVersion = Annotated[
    str | None, AfterValidator(_check(_VERSION_RE, "Use the format MAJOR.MINOR.PATCH, e.g. 1.4.0."))
]
OptionalMessage = Annotated[str | None, StringConstraints(max_length=500), AfterValidator(_blank_to_none)]
AppName = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]


def version_tuple(version: str) -> tuple[int, int, int]:
    major, minor, patch = (int(part) for part in version.split("."))
    return major, minor, patch


# ---- admin: application settings -----------------------------------------


class AppSettingsOut(BaseModel):
    app_name: str
    logo_path: str | None
    logo_url: str | None = Field(None, description="Short-lived signed URL")
    support_email: str | None
    website_url: str | None
    facebook_url: str | None
    instagram_url: str | None
    twitter_url: str | None
    youtube_url: str | None
    terms_url: str | None
    privacy_url: str | None
    maintenance_mode: bool
    maintenance_message: str | None
    min_supported_version_android: str | None
    min_supported_version_ios: str | None
    latest_version_android: str | None
    latest_version_ios: str | None
    force_update: bool
    update_message: str | None
    store_url_android: str | None
    store_url_ios: str | None
    updated_by: UUID | None
    updated_at: datetime


class AppSettingsUpdate(BaseModel):
    """Send only the fields to change. A blank string clears an optional field."""

    model_config = ConfigDict(extra="forbid")

    app_name: AppName | None = None
    logo_path: Annotated[str | None, StringConstraints(max_length=300)] = None
    support_email: OptionalEmail = None
    website_url: OptionalUrl = None
    facebook_url: OptionalUrl = None
    instagram_url: OptionalUrl = None
    twitter_url: OptionalUrl = None
    youtube_url: OptionalUrl = None
    terms_url: OptionalUrl = None
    privacy_url: OptionalUrl = None
    maintenance_mode: bool | None = None
    maintenance_message: OptionalMessage = None
    min_supported_version_android: OptionalVersion = None
    min_supported_version_ios: OptionalVersion = None
    latest_version_android: OptionalVersion = None
    latest_version_ios: OptionalVersion = None
    force_update: bool | None = None
    update_message: OptionalMessage = None
    store_url_android: OptionalUrl = None
    store_url_ios: OptionalUrl = None

    @model_validator(mode="after")
    def _versions_consistent(self):
        for platform in ("android", "ios"):
            low = getattr(self, f"min_supported_version_{platform}")
            high = getattr(self, f"latest_version_{platform}")
            if low and high and version_tuple(low) > version_tuple(high):
                raise ValueError(f"The {platform} minimum supported version cannot be above the latest version.")
        return self


class LogoUploadRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    filename: str = Field(min_length=1, max_length=120)


# ---- admin: languages ------------------------------------------------------


class LanguageOut(BaseModel):
    code: str
    name: str
    native_name: str | None
    is_active: bool
    is_default: bool
    sort_order: int
    users: int = Field(0, description="Registered users whose language preference is this code")
    created_at: datetime
    updated_at: datetime


class LanguageCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    code: LanguageCode
    name: ShortName
    native_name: ShortName | None = None
    sort_order: int = Field(0, ge=0, le=100000)


class LanguageUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: ShortName | None = None
    native_name: ShortName | None = None
    sort_order: int | None = Field(None, ge=0, le=100000)
    is_active: bool | None = None


# ---- public config consumed by the customer app ---------------------------


class PublicLanguage(BaseModel):
    code: str
    name: str
    native_name: str | None
    is_default: bool


class PlatformVersions(BaseModel):
    min_supported: str | None
    latest: str | None
    store_url: str | None


class PublicConfig(BaseModel):
    app_name: str
    logo_url: str | None
    support_email: str | None
    links: dict[str, str | None]
    maintenance: dict[str, bool | str | None]
    force_update: bool = Field(
        description="Clients below `min_supported` must always update. When this is true, clients below `latest` "
        "must update too; otherwise they are only offered an optional update."
    )
    update_message: str | None
    android: PlatformVersions
    ios: PlatformVersions
    languages: list[PublicLanguage]
