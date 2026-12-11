from typing import Any
from uuid import UUID

from app.repositories.base import Repository, Row

PREFERENCE_COLUMNS = (
    "theme", "in_app_new_users", "in_app_feedback", "in_app_subscriptions", "in_app_referrals",
    "in_app_important_alerts", "email_enabled", "email_new_users", "email_feedback",
    "email_subscriptions", "email_important_alerts",
)  # fmt: skip


class AdminAccountRepository(Repository):
    def profile(self, user_id: UUID) -> Row | None:
        return self.one(
            "select id, email, full_name, role, avatar_path, created_at from public.profiles where id = %s",
            [user_id],
        )

    def update_profile(self, user_id: UUID, values: dict[str, Any]) -> None:
        columns = [c for c in values if c in {"full_name", "avatar_path"}]
        if columns:
            self.run(
                f"update public.profiles set {', '.join(f'{c} = %s' for c in columns)} where id = %s",
                [*(values[c] for c in columns), user_id],
            )

    def preferences(self, user_id: UUID) -> Row:
        """The stored row, or the column defaults when the admin never saved any."""
        self.run("insert into public.admin_preferences (user_id) values (%s) on conflict do nothing", [user_id])
        return self.one(
            f"select {', '.join(PREFERENCE_COLUMNS)} from public.admin_preferences where user_id = %s", [user_id]
        )

    def update_preferences(self, user_id: UUID, values: dict[str, Any]) -> None:
        columns = [c for c in values if c in PREFERENCE_COLUMNS]
        if columns:
            self.run(
                f"update public.admin_preferences set {', '.join(f'{c} = %s' for c in columns)} where user_id = %s",
                [*(values[c] for c in columns), user_id],
            )
