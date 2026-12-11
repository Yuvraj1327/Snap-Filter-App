import re
from datetime import date, datetime, timedelta
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, SecretStr, StringConstraints, field_validator

from app.schemas.common import LanguageCode, UserRole

_PHONE = re.compile(r"^\+?[0-9][0-9 ()-]{4,19}$")


class TokenVerification(BaseModel):
    valid: bool = True
    user_id: UUID
    email: str | None
    role: UserRole
    is_admin: bool
    token_expires_at: datetime


class Permissions(BaseModel):
    user_id: UUID
    role: UserRole
    is_customer: bool
    is_admin: bool
    is_active: bool


class MeOut(BaseModel):
    """The authenticated account."""

    id: UUID
    email: str | None
    role: UserRole
    is_admin: bool
    is_active: bool
    created_at: datetime


class ProfileOut(BaseModel):
    id: UUID
    email: str | None
    full_name: str | None
    language_code: str
    referral_code: str
    phone_number: str | None = None
    date_of_birth: date | None = None
    # Short-lived signed URL of the profile photo; null when there is none.
    photo_url: str | None = None
    created_at: datetime
    updated_at: datetime


class ProfileUpdate(BaseModel):
    """Only these fields are editable by the user. Anything else (role, is_active,
    referral_code, email...) is rejected with 422."""

    model_config = ConfigDict(extra="forbid")

    full_name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)] | None = None
    language_code: LanguageCode | None = None
    # Optional details. Send an explicit null (or an empty phone number) to clear one.
    phone_number: str | None = None
    date_of_birth: date | None = None

    @field_validator("phone_number")
    @classmethod
    def _phone(cls, value: str | None) -> str | None:
        if value is None:
            return None
        value = value.strip()
        if not value:
            return None
        digits = sum(ch.isdigit() for ch in value)
        if not _PHONE.match(value) or not 7 <= digits <= 15:
            raise ValueError("Enter a valid phone number, for example +91 98765 43210.")
        return value

    @field_validator("date_of_birth")
    @classmethod
    def _birth_date(cls, value: date | None) -> date | None:
        if value is None:
            return None
        # One day of slack so a user ahead of UTC is not rejected for "today".
        if value > date.today() + timedelta(days=1) or value < date(1900, 1, 1):
            raise ValueError("Enter a real date of birth.")
        return value


class LanguageOut(BaseModel):
    language_code: str


class LanguageUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    language_code: LanguageCode


class PhotoUploadRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    filename: str = Field(min_length=1, max_length=120)


class PhotoPathUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    photo_path: str = Field(min_length=1, max_length=300)


Theme = Literal["light", "dark", "system"]


class PreferencesOut(BaseModel):
    """The customer's saved app preferences (separate from admin preferences)."""

    theme: Theme
    push_enabled: bool


class PreferencesUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    theme: Theme | None = None
    push_enabled: bool | None = None


class AccountDeletionRequest(BaseModel):
    """Permanent deletion needs the current password and an explicit confirmation."""

    model_config = ConfigDict(extra="forbid")

    password: SecretStr = Field(min_length=1, max_length=256)
    confirm: Literal[True]
