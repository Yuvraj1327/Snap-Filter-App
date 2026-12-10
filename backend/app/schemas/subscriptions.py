from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

from app.schemas.common import Platform, ShortName, SubscriptionStatus

CurrencyCode = Annotated[str, StringConstraints(pattern=r"^[A-Z]{3}$")]


class PlanOut(BaseModel):
    id: UUID
    name: str
    description: str | None
    price_amount: float
    currency_code: str
    duration_days: int
    android_product_id: str | None
    ios_product_id: str | None
    sort_order: int


class AdminPlanOut(PlanOut):
    is_active: bool
    created_at: datetime
    updated_at: datetime


class PlanCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: ShortName
    description: str | None = Field(None, max_length=1000)
    price_amount: float = Field(ge=0, le=99999999)
    currency_code: CurrencyCode
    duration_days: int = Field(gt=0, le=3660)
    android_product_id: str | None = Field(None, min_length=1, max_length=200)
    ios_product_id: str | None = Field(None, min_length=1, max_length=200)
    sort_order: int = 0


class PlanUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: ShortName | None = None
    description: str | None = Field(None, max_length=1000)
    price_amount: float | None = Field(None, ge=0, le=99999999)
    currency_code: CurrencyCode | None = None
    duration_days: int | None = Field(None, gt=0, le=3660)
    android_product_id: str | None = Field(None, min_length=1, max_length=200)
    ios_product_id: str | None = Field(None, min_length=1, max_length=200)
    sort_order: int | None = None


class SubscriptionOut(BaseModel):
    id: UUID
    plan_id: UUID
    plan_name: str
    status: SubscriptionStatus
    is_valid: bool = Field(description="active/cancelled and currently inside its validity window")
    source: Literal["store", "manual"]
    platform: Platform | None
    starts_at: datetime
    expires_at: datetime
    cancelled_at: datetime | None
    created_at: datetime


class SubscriptionStatusOut(BaseModel):
    is_subscribed: bool
    subscription: SubscriptionOut | None


class VerifyPurchaseRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    platform: Platform
    product_id: str = Field(min_length=1, max_length=200)
    purchase_token: str = Field(min_length=1, max_length=8192, description="Receipt / purchase token from the store")


class AdminSubscriptionOut(SubscriptionOut):
    user_id: UUID
    user_email: str | None
    user_full_name: str | None
    store_transaction_id: str | None
    updated_at: datetime


class SubscriptionGrant(BaseModel):
    """Manual grant by an admin. Never marked as a store purchase."""

    model_config = ConfigDict(extra="forbid")

    user_id: UUID
    plan_id: UUID
    starts_at: datetime | None = Field(None, description="Defaults to now")
    expires_at: datetime | None = Field(None, description="Defaults to starts_at + plan duration")

    @model_validator(mode="after")
    def _tz_aware(self):
        for value in (self.starts_at, self.expires_at):
            if value is not None and value.tzinfo is None:
                raise ValueError("datetimes must include a timezone offset")
        return self


class SubscriptionAdminUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    status: SubscriptionStatus | None = None
    expires_at: datetime | None = None
    cancelled_at: datetime | None = None

    @model_validator(mode="after")
    def _tz_aware(self):
        for value in (self.expires_at, self.cancelled_at):
            if value is not None and value.tzinfo is None:
                raise ValueError("datetimes must include a timezone offset")
        return self
