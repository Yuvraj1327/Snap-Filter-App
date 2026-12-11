"""Devices, the customer notification inbox, and the admin send workflow.

The inbox is separate from push delivery. Sending is refused (503) while no push
provider is configured, and a delivery is only ever marked `sent` when the
provider reports success for at least one of the user's devices.
"""

import logging
from collections import defaultdict
from uuid import UUID

import psycopg
from psycopg import Connection

from app.core.exceptions import (
    ConflictError,
    NotFoundError,
    ServiceUnavailableError,
    UnprocessableError,
)
from app.integrations.push import TOKEN_INVALID, PushMessage, PushProvider
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.notifications import DeviceRepository, NotificationRepository
from app.repositories.user_preferences import UserPreferencesRepository
from app.schemas.common import Page
from app.schemas.notifications import (
    AdminNotificationOut,
    DeliveryCounts,
    DeviceOut,
    DeviceRegister,
    DeviceUpdate,
    InboxItem,
    InboxPage,
    NotificationCreate,
    SendRequest,
    SendResult,
)
from app.utils.pagination import PageParams

logger = logging.getLogger(__name__)

_BATCH = 200  # recipients processed per batch


class NotificationService:
    def __init__(self, conn: Connection[Row], push: PushProvider | None) -> None:
        self.conn = conn
        self.devices = DeviceRepository(conn)
        self.notifications = NotificationRepository(conn)
        self.preferences = UserPreferencesRepository(conn)
        self.push = push

    # ================= customer =================
    def register_device(self, user: CurrentUser, body: DeviceRegister) -> DeviceOut:
        return DeviceOut(**self.devices.upsert(user.id, body.platform, body.push_token))

    def update_device(self, user: CurrentUser, device_id: UUID, body: DeviceUpdate) -> DeviceOut:
        try:
            row = self.devices.update(user.id, device_id, body.push_token, body.platform)
        except psycopg.errors.UniqueViolation:
            raise ConflictError("This push token is already registered.", code="push_token_in_use") from None
        if row is None:
            raise NotFoundError("Device not found.", code="device_not_found")
        return DeviceOut(**row)

    def remove_device(self, user: CurrentUser, device_id: UUID) -> None:
        if self.devices.delete(user.id, device_id) == 0:
            raise NotFoundError("Device not found.", code="device_not_found")

    def inbox(self, user: CurrentUser, page: PageParams, unread_only: bool) -> InboxPage:
        rows, total = self.notifications.inbox(user.id, unread_only, page.page_size, page.offset)
        return InboxPage(
            items=[InboxItem(**r) for r in rows],
            total=total,
            page=page.page,
            page_size=page.page_size,
            unread_count=self.notifications.unread_count(user.id),
        )

    def mark_read(self, user: CurrentUser, notification_id: UUID) -> None:
        if self.notifications.mark_read(user.id, notification_id) == 0:
            raise NotFoundError("Notification not found.", code="notification_not_found")

    # ================= admin =================
    @staticmethod
    def _out(row: Row) -> AdminNotificationOut:
        return AdminNotificationOut(
            id=row["id"],
            title=row["title"],
            body=row["body"],
            created_by=row["created_by"],
            sent_at=row["sent_at"],
            created_at=row["created_at"],
            deliveries=DeliveryCounts(
                recipients=row["recipients"],
                pending=row["pending"],
                sent=row["sent"],
                failed=row["failed"],
                read=row["read"],
            ),
        )

    def admin_create(self, admin: CurrentUser, body: NotificationCreate) -> AdminNotificationOut:
        new_id = self.notifications.create(body.title, body.body, admin.id)
        return self.admin_get(new_id)

    def admin_list(self, page: PageParams) -> Page[AdminNotificationOut]:
        rows, total = self.notifications.list_with_stats(page.page_size, page.offset)
        return Page(items=[self._out(r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def admin_get(self, notification_id: UUID) -> AdminNotificationOut:
        row = self.notifications.get_with_stats(notification_id)
        if row is None:
            raise NotFoundError("Notification not found.", code="notification_not_found")
        return self._out(row)

    def admin_send(self, notification_id: UUID, body: SendRequest) -> SendResult:
        if self.push is None:
            raise ServiceUnavailableError(
                "No push notification provider is configured, so nothing was sent.",
                code="push_provider_not_configured",
            )
        notification = self.notifications.get(notification_id)
        if notification is None:
            raise NotFoundError("Notification not found.", code="notification_not_found")
        if notification["sent_at"] is not None:
            raise ConflictError("This notification has already been sent.", code="already_sent")

        audience = body.audience
        user_ids: list[UUID] | None = None
        if audience.type == "users":
            wanted = list(dict.fromkeys(audience.user_ids))
            found = self.notifications.existing_active_user_ids(wanted)
            missing = [str(u) for u in wanted if u not in found]
            if missing:
                raise UnprocessableError(
                    "Some recipients do not exist or are disabled.",
                    code="invalid_recipients",
                    details={"user_ids": missing},
                )
            user_ids = wanted

        with self.conn.transaction():
            self.notifications.create_deliveries(notification_id, user_ids)

        self._dispatch(notification)
        self.notifications.mark_sent(notification_id)
        summary = self.notifications.delivery_summary(notification_id)
        return SendResult(
            notification_id=notification_id,
            recipients=summary["recipients"],
            sent=summary["sent"],
            failed=summary["failed"],
        )

    def _dispatch(self, notification: Row) -> None:
        assert self.push is not None
        while True:
            batch = self.notifications.pending_deliveries(notification["id"], _BATCH)
            if not batch:
                return
            user_ids = [d["user_id"] for d in batch]
            # Customers who turned push off in Settings get no push; the message stays in their inbox.
            opted_out = self.preferences.push_disabled_among(user_ids)
            tokens_by_user: dict[UUID, list[Row]] = defaultdict(list)
            for device in self.notifications.devices_for_users([u for u in user_ids if u not in opted_out]):
                tokens_by_user[device["user_id"]].append(device)

            messages: list[PushMessage] = []
            owners: list[UUID] = []
            for delivery in batch:
                if delivery["user_id"] in opted_out:
                    continue
                for device in tokens_by_user.get(delivery["user_id"], []):
                    messages.append(
                        PushMessage(
                            device["push_token"],
                            device["platform"],
                            notification["title"],
                            notification["body"],
                            # Lets the app open the inbox item when the notification is tapped.
                            data={"notification_id": str(notification["id"]), "type": "notification"},
                        )
                    )
                    owners.append(delivery["user_id"])

            results = self.push.send(messages) if messages else []
            ok: set[UUID] = set()
            errors: dict[UUID, str] = {}
            for owner, result in zip(owners, results, strict=True):
                if result.error == TOKEN_INVALID:
                    self.devices.delete_by_token(result.token)  # uninstalled/rotated: stop sending to it
                if result.success:
                    ok.add(owner)
                else:
                    errors[owner] = result.error or "push provider reported a failure"

            for delivery in batch:
                uid = delivery["user_id"]
                if uid in opted_out:
                    self.notifications.set_delivery_result(
                        delivery["id"], "failed", "recipient turned off push notifications"
                    )
                elif uid in ok:
                    self.notifications.set_delivery_result(delivery["id"], "sent", None)
                else:
                    reason = errors.get(uid, "no registered devices")
                    self.notifications.set_delivery_result(delivery["id"], "failed", reason[:500])
