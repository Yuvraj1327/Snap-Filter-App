"""Read-only revenue queries.

There is no payments table: a revenue event is a subscription that was created from a store purchase confirmed by Google Play /
the App Store (`user_subscriptions.platform is not null`), valued at its plan's reference price and dated by when the backend first
verified it (`created_at`). Manual admin grants (`platform is null`) are never revenue. All ranges are UTC `[start, end)`.
"""

from datetime import datetime
from uuid import UUID

from app.repositories.base import Repository, Row, Where, like_pattern

_FROM = """public.user_subscriptions s
           join public.subscription_plans p on p.id = s.plan_id
           join public.profiles pr on pr.id = s.user_id"""
_VALID = "(s.status in ('active', 'cancelled') and s.starts_at <= now() and s.expires_at > now())"
_MONEY = "p.currency_code as currency, coalesce(sum(p.price_amount), 0)::float as amount, count(*) as transactions"


def _store(start: datetime | None = None, end: datetime | None = None) -> Where:
    w = Where().add("s.platform is not null")
    if start is not None:
        w.add("s.created_at >= %s", start)
    if end is not None:
        w.add("s.created_at < %s", end)
    return w


class RevenueRepository(Repository):
    def totals(self, start: datetime | None = None, end: datetime | None = None) -> list[Row]:
        w = _store(start, end)
        return self.all(f"select {_MONEY} from {_FROM} {w.sql} group by 1 order by 1", w.params)

    def daily(self, start: datetime, end: datetime) -> list[Row]:
        w = _store(start, end)
        return self.all(
            f"""select (s.created_at at time zone 'UTC')::date as day, {_MONEY}
                from {_FROM} {w.sql} group by 1, 2 order by 1, 2""",
            w.params,
        )

    def monthly(self, start: datetime) -> list[Row]:
        w = _store(start)
        return self.all(
            f"""select to_char(s.created_at at time zone 'UTC', 'YYYY-MM') as month, {_MONEY}
                from {_FROM} {w.sql} group by 1, 2 order by 1, 2""",
            w.params,
        )

    def yearly(self) -> list[Row]:
        w = _store()
        return self.all(
            f"""select extract(year from s.created_at at time zone 'UTC')::int as year, {_MONEY}
                from {_FROM} {w.sql} group by 1, 2 order by 1, 2""",
            w.params,
        )

    def by_platform(self, start: datetime, end: datetime) -> list[Row]:
        w = _store(start, end)
        return self.all(
            f"select s.platform, {_MONEY} from {_FROM} {w.sql} group by 1, 2 order by 1, 2", w.params
        )

    def by_plan(self, start: datetime, end: datetime) -> list[Row]:
        w = _store(start, end)
        return self.all(
            f"""select p.id as plan_id, p.name as plan_name, {_MONEY}
                from {_FROM} {w.sql} group by p.id, p.name, p.currency_code order by amount desc, p.name""",
            w.params,
        )

    def manual_grants(self, start: datetime | None = None, end: datetime | None = None) -> int:
        w = Where().add("s.platform is null")
        if start is not None:
            w.add("s.created_at >= %s", start)
        if end is not None:
            w.add("s.created_at < %s", end)
        return int(self.scalar(f"select count(*) from public.user_subscriptions s {w.sql}", w.params))

    def store_transactions(self) -> int:
        return int(self.scalar("select count(*) from public.user_subscriptions where platform is not null"))

    def plan_stats(self) -> Row:
        return self.one(
            """select count(*) as total,
                      count(*) filter (where is_active) as active,
                      count(*) filter (where android_product_id is not null or ios_product_id is not null) as with_store_product
               from public.subscription_plans"""
        )

    def transactions(
        self,
        *,
        start: datetime,
        end: datetime,
        platform: str | None,
        plan_id: UUID | None,
        q: str | None,
        limit: int,
        offset: int,
    ) -> tuple[list[Row], int]:
        w = _store(start, end)
        if platform:
            w.add("s.platform = %s", platform)
        if plan_id:
            w.add("s.plan_id = %s", plan_id)
        if q:
            pattern = like_pattern(q)
            w.add("(pr.email ilike %s or s.store_transaction_id ilike %s)", pattern, pattern)
        columns = f"""s.id, s.created_at as recorded_at, s.user_id, pr.email as user_email, s.plan_id, p.name as plan_name,
                      s.platform, s.store_transaction_id, s.status, {_VALID} as is_valid, s.starts_at, s.expires_at,
                      p.price_amount::float as amount, p.currency_code as currency"""
        return self.page(columns, f"{_FROM} {w.sql}", w.params, "s.created_at desc, s.id", limit, offset)
