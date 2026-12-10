from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class ReferralInfo(BaseModel):
    referral_code: str
    total_referred: int
    was_referred: bool = Field(description="Whether this user has already applied someone's code")


class ReferralCodeRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    code: str = Field(min_length=1, max_length=32)


class ReferralValidation(BaseModel):
    valid: bool


class ReferralOut(BaseModel):
    id: UUID
    created_at: datetime


class ReferralApplied(BaseModel):
    id: UUID
    referral_code_used: str
    created_at: datetime
