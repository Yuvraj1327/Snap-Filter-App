from typing import Any
from uuid import UUID

from app.repositories.base import Repository, Row

_COLUMNS = "theme, push_enabled"
_EDITABLE = frozenset({"theme", "push_enabled"})


class UserPreferencesRepository(Repository):
    """Customer app preferences (the admin panel has its own `admin_preferences`)."""

    def get(self, user_id: UUID) -> Row:
        """The user's preferences; the row is created with its defaults on first use."""
        self.run("insert into public.user_preferences (user_id) values (%s) on conflict do nothing", [user_id])
        return self.one(f"select {_COLUMNS} from public.user_preferences where user_id = %s", [user_id])

    def update(self, user_id: UUID, values: dict[str, Any]) -> Row:
        self.get(user_id)  # make sure the row exists
        columns = [c for c in values if c in _EDITABLE]
        assignments = ", ".join(f"{c} = %s" for c in columns)
        return self.one(
            f"update public.user_preferences set {assignments} where user_id = %s returning {_COLUMNS}",
            [*(values[c] for c in columns), user_id],
        )

    def push_disabled_among(self, user_ids: list[UUID]) -> set[UUID]:
        rows = self.all(
            "select user_id from public.user_preferences where user_id = any(%s) and not push_enabled", [user_ids]
        )
        return {r["user_id"] for r in rows}
