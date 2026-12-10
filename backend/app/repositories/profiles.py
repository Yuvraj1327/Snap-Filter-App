from typing import Any
from uuid import UUID

from app.repositories.base import Repository, Row, Where, like_pattern

PROFILE_COLUMNS = "id, email, full_name, language_code, role, is_active, referral_code, created_at, updated_at"
SELF_EDITABLE = frozenset({"full_name", "language_code"})
ADMIN_EDITABLE = frozenset({"full_name", "language_code", "role", "is_active"})


class ProfileRepository(Repository):
    def get(self, user_id: UUID) -> Row | None:
        return self.one(f"select {PROFILE_COLUMNS} from public.profiles where id = %s", [user_id])

    def get_by_referral_code(self, code: str) -> Row | None:
        return self.one(f"select {PROFILE_COLUMNS} from public.profiles where referral_code = %s", [code])

    def update_self(self, user_id: UUID, values: dict[str, Any]) -> Row | None:
        return self.update_by_id("profiles", user_id, values, SELF_EDITABLE, PROFILE_COLUMNS)

    def update_admin(self, user_id: UUID, values: dict[str, Any]) -> Row | None:
        return self.update_by_id("profiles", user_id, values, ADMIN_EDITABLE, PROFILE_COLUMNS)

    def list(
        self,
        *,
        q: str | None,
        role: str | None,
        is_active: bool | None,
        limit: int,
        offset: int,
    ) -> tuple[list[Row], int]:
        w = Where()
        if q:
            pattern = like_pattern(q)
            w.add("(email ilike %s or full_name ilike %s)", pattern, pattern)
        if role:
            w.add("role = %s", role)
        if is_active is not None:
            w.add("is_active = %s", is_active)
        return self.page(
            PROFILE_COLUMNS, f"public.profiles {w.sql}", w.params, "created_at desc, id", limit, offset
        )

    def user_counts(self, user_id: UUID) -> Row:
        return self.one(
            """
            select
              (select count(*) from public.referrals where referrer_id = %(u)s) as referrals_made,
              exists (select 1 from public.referrals where referred_id = %(u)s) as was_referred,
              (select count(*) from public.user_devices where user_id = %(u)s) as registered_devices
            """,
            {"u": user_id},
        )
