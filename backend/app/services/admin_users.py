from uuid import UUID

from psycopg import Connection

from app.core.exceptions import ForbiddenError, NotFoundError
from app.models.user import CurrentUser
from app.repositories.base import Row
from app.repositories.profiles import ProfileRepository
from app.repositories.subscriptions import SubscriptionRepository
from app.schemas.admin import AdminUserDetail, AdminUserOut, AdminUserUpdate
from app.schemas.common import Page
from app.schemas.subscriptions import SubscriptionOut
from app.utils.pagination import PageParams


class AdminUserService:
    def __init__(self, conn: Connection[Row]) -> None:
        self.profiles = ProfileRepository(conn)
        self.subs = SubscriptionRepository(conn)

    def list(
        self, page: PageParams, *, q: str | None, role: str | None, is_active: bool | None
    ) -> Page[AdminUserOut]:
        rows, total = self.profiles.list(q=q, role=role, is_active=is_active, limit=page.page_size, offset=page.offset)
        return Page(items=[AdminUserOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def detail(self, user_id: UUID) -> AdminUserDetail:
        row = self.profiles.get(user_id)
        if row is None:
            raise NotFoundError("User not found.", code="user_not_found")
        counts = self.profiles.user_counts(user_id)
        current = self.subs.current_for_user(user_id)
        return AdminUserDetail(
            **row,
            current_subscription=SubscriptionOut(**current) if current else None,
            referrals_made=counts["referrals_made"],
            was_referred=counts["was_referred"],
            registered_devices=counts["registered_devices"],
        )

    def update(self, actor: CurrentUser, user_id: UUID, body: AdminUserUpdate) -> AdminUserDetail:
        values = {k: v for k, v in body.model_dump().items() if v is not None}
        # Admins cannot lock themselves out or demote themselves. Because of this
        # rule there is always at least one admin left after any change.
        if user_id == actor.id and ("role" in values or "is_active" in values):
            raise ForbiddenError(
                "You cannot change your own role or account status.", code="cannot_modify_self"
            )
        if values:
            if self.profiles.update_admin(user_id, values) is None:
                raise NotFoundError("User not found.", code="user_not_found")
        return self.detail(user_id)
