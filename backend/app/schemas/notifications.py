from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

from app.schemas.common import Page, Platform

PushToken = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=4096)]


# ---- devices ---------------------------------------------------------------


class DeviceRegister(BaseModel):
    model_config = ConfigDict(extra="forbid")

    platform: Platform
    push_token: PushToken


class DeviceUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    push_token: PushToken
    platform: Platform | None = None


class DeviceOut(BaseModel):
    id: UUID
    platform: Platform
    created_at: datetime
    updated_at: datetime


# ---- customer inbox --------------------------------------------------------


class InboxItem(BaseModel):
    id: UUID = Field(description="Notification id")
    title: str
    body: str
    created_at: datetime
    read_at: datetime | None
    is_read: bool


class InboxPage(Page[InboxItem]):
    unread_count: int


# ---- admin -----------------------------------------------------------------


class NotificationCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=200)]
    body: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=2000)]


class DeliveryCounts(BaseModel):
    recipients: int = 0
    pending: int = 0
    sent: int = 0
    failed: int = 0
    read: int = 0


class AdminNotificationOut(BaseModel):
    id: UUID
    title: str
    body: str
    created_by: UUID | None
    sent_at: datetime | None
    created_at: datetime
    deliveries: DeliveryCounts


class SendAudience(BaseModel):
    """Who receives the notification."""

    model_config = ConfigDict(extra="forbid")

    type: Literal["all", "users"] = "all"
    user_ids: list[UUID] = Field(default_factory=list, max_length=10000)

    @model_validator(mode="after")
    def _check(self):
        if self.type == "users" and not self.user_ids:
            raise ValueError("user_ids is required when type is 'users'")
        if self.type == "all" and self.user_ids:
            raise ValueError("user_ids must be empty when type is 'all'")
        return self


class SendRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    audience: SendAudience = Field(default_factory=SendAudience)


class SendResult(BaseModel):
    notification_id: UUID
    recipients: int
    sent: int
    failed: int
