"""Customer feedback / support requests and their admin management."""

from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints

from app.schemas.common import Platform

FeedbackType = Literal["feedback", "bug", "suggestion", "support", "other"]
FeedbackStatus = Literal["open", "in_progress", "resolved", "closed"]
Text = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)]


class FeedbackCreate(BaseModel):
    """Sent by the customer app. The user is taken from the token."""

    model_config = ConfigDict(extra="forbid")

    type: FeedbackType = "feedback"
    subject: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=150)] | None = None
    message: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=4000)]
    platform: Platform | None = None
    app_version: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=30)] | None = None


class FeedbackReceived(BaseModel):
    id: UUID
    status: FeedbackStatus
    created_at: datetime


class AdminFeedbackOut(BaseModel):
    id: UUID
    user_id: UUID | None
    user_email: str | None = Field(None, description="Current account email, or the address captured at submission")
    user_name: str | None
    type: FeedbackType
    subject: str | None
    message: str
    status: FeedbackStatus
    admin_note: str | None
    platform: Platform | None
    app_version: str | None
    resolved_at: datetime | None
    created_at: datetime
    updated_at: datetime


class AdminFeedbackUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    status: FeedbackStatus | None = None
    admin_note: Annotated[str, StringConstraints(max_length=2000)] | None = None


class FeedbackSummary(BaseModel):
    total: int
    open: int
    in_progress: int
    resolved: int
    closed: int
