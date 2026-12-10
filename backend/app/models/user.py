from dataclasses import dataclass
from datetime import datetime
from uuid import UUID


@dataclass(frozen=True)
class CurrentUser:
    """The verified caller: identity from the Supabase token, role and status from
    the `profiles` table (never from token claims)."""

    id: UUID
    email: str | None
    full_name: str | None
    language_code: str
    role: str
    is_active: bool
    referral_code: str
    created_at: datetime
    token_expires_at: datetime

    @property
    def is_admin(self) -> bool:
        return self.role == "admin"
