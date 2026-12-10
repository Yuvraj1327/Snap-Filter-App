import json
from datetime import datetime
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.schemas.common import Platform

# Event types the mobile app may report. Extend deliberately: reports group by these.
CLIENT_EVENT_TYPES = ("app_open", "first_open", "filter_viewed", "filter_applied", "photo_captured")
MAX_METADATA_BYTES = 2048


class UsageEventCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    event_type: str = Field(description=f"One of: {', '.join(CLIENT_EVENT_TYPES)}")
    filter_id: UUID | None = None
    platform: Platform | None = None
    metadata: dict[str, Any] = Field(default_factory=dict)

    @field_validator("event_type")
    @classmethod
    def _known_type(cls, value: str) -> str:
        if value not in CLIENT_EVENT_TYPES:
            raise ValueError(f"event_type must be one of {list(CLIENT_EVENT_TYPES)}")
        return value

    @field_validator("metadata")
    @classmethod
    def _small(cls, value: dict[str, Any]) -> dict[str, Any]:
        if len(json.dumps(value, default=str)) > MAX_METADATA_BYTES:
            raise ValueError(f"metadata must be at most {MAX_METADATA_BYTES} bytes of JSON")
        return value


class UsageEventOut(BaseModel):
    id: int
    event_type: str
    created_at: datetime
