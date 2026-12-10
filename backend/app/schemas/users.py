from datetime import datetime
from typing import Annotated
from uuid import UUID

from pydantic import BaseModel, ConfigDict, StringConstraints

from app.schemas.common import LanguageCode, UserRole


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
    created_at: datetime
    updated_at: datetime


class ProfileUpdate(BaseModel):
    """Only these fields are editable by the user. Anything else (role, is_active,
    referral_code, email...) is rejected with 422."""

    model_config = ConfigDict(extra="forbid")

    full_name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)] | None = None
    language_code: LanguageCode | None = None


class LanguageOut(BaseModel):
    language_code: str


class LanguageUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    language_code: LanguageCode
