from typing import Any
from uuid import UUID

from app.repositories.base import Repository, Row

_STATS = """
    count(d.id) as recipients,
    count(d.id) filter (where d.status = 'pending') as pending,
    count(d.id) filter (where d.status = 'sent') as sent,
    count(d.id) filter (where d.status = 'failed') as failed,
    count(d.read_at) as read
"""
_NOTIFICATION_STATS_SQL = f"""
    select n.id, n.title, n.body, n.created_by, n.sent_at, n.created_at, {_STATS}
    from public.notifications n
    left join public.notification_deliveries d on d.notification_id = n.id
"""


class DeviceRepository(Repository):
    def upsert(self, user_id: UUID, platform: str, token: str) -> Row:
        # A token already stored for another account is re-assigned to the caller
        # (same physical device, new login).
        return self.one(
            """insert into public.user_devices (user_id, platform, push_token) values (%s, %s, %s)
               on conflict (push_token) do update
                 set user_id = excluded.user_id, platform = excluded.platform
               returning id, platform, created_at, updated_at""",
            [user_id, platform, token],
        )

    def update(self, user_id: UUID, device_id: UUID, token: str, platform: str | None) -> Row | None:
        return self.one(
            """update public.user_devices set push_token = %s, platform = coalesce(%s::public.app_platform, platform)
               where id = %s and user_id = %s
               returning id, platform, created_at, updated_at""",
            [token, platform, device_id, user_id],
        )

    def delete_by_token(self, push_token: str) -> int:
        return self.run("delete from public.user_devices where push_token = %s", [push_token])

    def delete(self, user_id: UUID, device_id: UUID) -> int:
        return self.run("delete from public.user_devices where id = %s and user_id = %s", [device_id, user_id])


class NotificationRepository(Repository):
    # ---- customer inbox (always scoped by user_id) ----
    def inbox(self, user_id: UUID, unread_only: bool, limit: int, offset: int) -> tuple[list[Row], int]:
        extra = " and d.read_at is null" if unread_only else ""
        return self.page(
            "n.id, n.title, n.body, n.created_at, d.read_at, (d.read_at is not null) as is_read",
            f"""public.notification_deliveries d
                join public.notifications n on n.id = d.notification_id
                where d.user_id = %s{extra}""",
            [user_id],
            "n.created_at desc, n.id",
            limit,
            offset,
        )

    def unread_count(self, user_id: UUID) -> int:
        return int(
            self.scalar(
                "select count(*) from public.notification_deliveries where user_id = %s and read_at is null", [user_id]
            )
        )

    def mark_read(self, user_id: UUID, notification_id: UUID) -> int:
        return self.run(
            """update public.notification_deliveries set read_at = coalesce(read_at, now())
               where user_id = %s and notification_id = %s""",
            [user_id, notification_id],
        )

    # ---- admin ----
    def create(self, title: str, body: str, created_by: UUID) -> UUID:
        return self.scalar(
            "insert into public.notifications (title, body, created_by) values (%s, %s, %s) returning id",
            [title, body, created_by],
        )

    def list_with_stats(self, limit: int, offset: int) -> tuple[list[Row], int]:
        total = int(self.scalar("select count(*) from public.notifications"))
        rows = self.all(
            f"""{_NOTIFICATION_STATS_SQL} group by n.id order by n.created_at desc, n.id limit %s offset %s""",
            [limit, offset],
        )
        return rows, total

    def get_with_stats(self, notification_id: UUID) -> Row | None:
        return self.one(f"{_NOTIFICATION_STATS_SQL} where n.id = %s group by n.id", [notification_id])

    def get(self, notification_id: UUID) -> Row | None:
        return self.one("select * from public.notifications where id = %s", [notification_id])

    def existing_active_user_ids(self, user_ids: list[UUID]) -> set[UUID]:
        rows = self.all(
            "select id from public.profiles where is_active and id = any(%s)", [user_ids]
        )
        return {r["id"] for r in rows}

    def create_deliveries(self, notification_id: UUID, user_ids: list[UUID] | None) -> int:
        """Insert pending deliveries (idempotent). user_ids=None means every active user."""
        if user_ids is None:
            return self.run(
                """insert into public.notification_deliveries (notification_id, user_id)
                   select %s, id from public.profiles where is_active
                   on conflict (notification_id, user_id) do nothing""",
                [notification_id],
            )
        return self.run(
            """insert into public.notification_deliveries (notification_id, user_id)
               select %s, u from unnest(%s::uuid[]) as u
               on conflict (notification_id, user_id) do nothing""",
            [notification_id, user_ids],
        )

    def pending_deliveries(self, notification_id: UUID, limit: int) -> list[Row]:
        return self.all(
            """select d.id, d.user_id from public.notification_deliveries d
               where d.notification_id = %s and d.status = 'pending' order by d.created_at, d.id limit %s""",
            [notification_id, limit],
        )

    def devices_for_users(self, user_ids: list[UUID]) -> list[Row]:
        return self.all(
            "select user_id, platform, push_token from public.user_devices where user_id = any(%s)", [user_ids]
        )

    def set_delivery_result(self, delivery_id: UUID, status: str, error: str | None) -> None:
        self.run(
            """update public.notification_deliveries
               set status = %s::public.delivery_status, error_message = %s,
                   sent_at = case when %s then now() else null end
               where id = %s""",
            [status, error, status == "sent", delivery_id],
        )

    def mark_sent(self, notification_id: UUID) -> None:
        self.run("update public.notifications set sent_at = now() where id = %s and sent_at is null", [notification_id])

    def count_pending(self, notification_id: UUID) -> int:
        return int(
            self.scalar(
                "select count(*) from public.notification_deliveries where notification_id = %s and status = 'pending'",
                [notification_id],
            )
        )

    def delivery_summary(self, notification_id: UUID) -> dict[str, Any]:
        return self.one(
            """select count(*) as recipients,
                      count(*) filter (where status = 'sent') as sent,
                      count(*) filter (where status = 'failed') as failed
               from public.notification_deliveries where notification_id = %s""",
            [notification_id],
        )
