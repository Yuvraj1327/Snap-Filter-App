from uuid import UUID

from psycopg import Connection

from app.core.exceptions import NotFoundError
from app.repositories.base import Row
from app.repositories.referrals import ReferralRepository
from app.schemas.admin import DailyCount
from app.schemas.admin_extra import AdminReferralOut, ReferralSummary, TopReferrer
from app.schemas.common import Page
from app.utils.pagination import PageParams


class AdminReferralService:
    def __init__(self, conn: Connection[Row]) -> None:
        self.referrals = ReferralRepository(conn)

    def list(self, page: PageParams, *, q: str | None, referrer_id: UUID | None) -> Page[AdminReferralOut]:
        rows, total = self.referrals.list_all(q=q, referrer_id=referrer_id, limit=page.page_size, offset=page.offset)
        return Page(items=[AdminReferralOut(**r) for r in rows], total=total, page=page.page, page_size=page.page_size)

    def summary(self) -> ReferralSummary:
        totals = self.referrals.totals()
        users = self.referrals.user_count()
        return ReferralSummary(
            **totals,
            referred_share_of_users=round(totals["total"] / users, 4) if users else None,
            top_referrers=[TopReferrer(**r) for r in self.referrals.top_referrers()],
            series=[DailyCount(**r) for r in self.referrals.series_last_30_days()],
        )

    def revoke(self, referral_id: UUID) -> None:
        if self.referrals.delete(referral_id) == 0:
            raise NotFoundError("Referral not found.", code="referral_not_found")
