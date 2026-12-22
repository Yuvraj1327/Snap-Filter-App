"""Admin revenue reporting.

HONESTY RULES (see schemas/admin_revenue.py): the system stores no payment amounts, so nothing here is a settled payment.
A figure is a store-verified subscription priced at its plan's reference price. Manual grants are excluded, currencies are never
mixed, and when no store purchase exists every figure is simply empty: nothing is estimated, projected or invented. The response
also lists what is missing for exact revenue so the admin panel can show the real state of monetization.
"""

from datetime import date, datetime, timezone
from uuid import UUID

from psycopg import Connection

from app.integrations.purchases import PurchaseVerifier
from app.repositories.base import Row
from app.repositories.revenue import RevenueRepository
from app.schemas.admin_revenue import (
    DailyRevenue,
    MissingIntegration,
    MonetizationStatus,
    MoneyTotal,
    MonthlyRevenue,
    PlanRevenue,
    PlatformRevenue,
    RevenueOverview,
    RevenueTransaction,
    YearlyRevenue,
)
from app.schemas.common import Page
from app.services.reports import resolve_range
from app.utils.pagination import PageParams

MONTHS_SHOWN = 12


def _month_start(day: date) -> datetime:
    return datetime(day.year, day.month, 1, tzinfo=timezone.utc)


def _months_back(start: datetime, months: int) -> datetime:
    index = start.year * 12 + (start.month - 1) - months
    return datetime(index // 12, index % 12 + 1, 1, tzinfo=timezone.utc)


class AdminRevenueService:
    def __init__(self, conn: Connection[Row], purchase_verifier: PurchaseVerifier) -> None:
        self.repo = RevenueRepository(conn)
        self.verifier = purchase_verifier

    # ------------------------------------------------------------ status
    def monetization(self) -> MonetizationStatus:
        configured = getattr(self.verifier, "configured_platforms", lambda: frozenset())()
        plans = self.repo.plan_stats()
        store_transactions = self.repo.store_transactions()
        google, apple = "android" in configured, "ios" in configured
        missing: list[MissingIntegration] = []
        if not (google or apple):
            missing.append(
                MissingIntegration(
                    code="store_verification",
                    title="Store purchase verification",
                    detail="Configure Google Play (package name + Play Console service account) and/or the App Store Server API "
                    "credentials on the backend. Until then no purchase can be verified, so no subscription is ever recorded as paid.",
                )
            )
        if plans["with_store_product"] == 0:
            missing.append(
                MissingIntegration(
                    code="store_products",
                    title="Plans linked to store products",
                    detail="Add the Google Play / App Store product id to a subscription plan (Subscriptions > Plans) so a "
                    "verified purchase can be matched to it.",
                )
            )
        missing.append(
            MissingIntegration(
                code="payment_ledger",
                title="A ledger of settled payments",
                detail="The database keeps no paid amount, currency, tax, store fee, renewal or refund per payment: a purchase is one "
                "subscription row and renewals update it in place. Exact revenue needs a payment-transactions table filled from "
                "Google Play Real-time Developer Notifications and App Store Server Notifications (renewals, refunds, revocations). "
                "Until then amounts are the plans' reference prices, not money received.",
            )
        )
        return MonetizationStatus(
            google_play_verification=google,
            app_store_verification=apple,
            plans_total=plans["total"],
            plans_active=plans["active"],
            plans_with_store_product=plans["with_store_product"],
            store_transactions=store_transactions,
            manual_grants=self.repo.manual_grants(),
            has_revenue_data=store_transactions > 0,
            missing_integrations=missing,
        )

    # ------------------------------------------------------------ overview
    def overview(self, date_from: date | None, date_to: date | None) -> RevenueOverview:
        start_day, end_day, start, end = resolve_range(date_from, date_to)
        now = datetime.now(timezone.utc)
        this_month = _month_start(now.date())
        next_month = _months_back(this_month, -1)
        this_year = datetime(now.year, 1, 1, tzinfo=timezone.utc)
        next_year = datetime(now.year + 1, 1, 1, tzinfo=timezone.utc)
        first_month = _months_back(this_month, MONTHS_SHOWN - 1)

        def money(rows: list[Row]) -> list[MoneyTotal]:
            return [MoneyTotal(**r) for r in rows]

        return RevenueOverview(
            date_from=start_day,
            date_to=end_day,
            generated_at=now,
            monetization=self.monetization(),
            all_time=money(self.repo.totals()),
            this_month=money(self.repo.totals(this_month, next_month)),
            this_year=money(self.repo.totals(this_year, next_year)),
            selected_range=money(self.repo.totals(start, end)),
            daily=[DailyRevenue(**r) for r in self.repo.daily(start, end)],
            monthly=[MonthlyRevenue(**r) for r in self.repo.monthly(first_month)],
            yearly=[YearlyRevenue(**r) for r in self.repo.yearly()],
            by_platform=[PlatformRevenue(**r) for r in self.repo.by_platform(start, end)],
            by_plan=[PlanRevenue(**r) for r in self.repo.by_plan(start, end)],
            manual_grants_in_range=self.repo.manual_grants(start, end),
        )

    # ------------------------------------------------------------ transactions
    def transactions(
        self,
        page: PageParams,
        *,
        date_from: date | None,
        date_to: date | None,
        platform: str | None,
        plan_id: UUID | None,
        q: str | None,
    ) -> Page[RevenueTransaction]:
        _, _, start, end = resolve_range(date_from, date_to)
        rows, total = self.repo.transactions(
            start=start, end=end, platform=platform, plan_id=plan_id, q=q, limit=page.page_size, offset=page.offset
        )
        return Page(
            items=[RevenueTransaction(**r) for r in rows], total=total, page=page.page, page_size=page.page_size
        )

