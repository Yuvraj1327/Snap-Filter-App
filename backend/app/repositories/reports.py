"""Read-only aggregate queries for the admin dashboard and reports.

Only data the system really records is reported: profiles, subscriptions, filters
and `usage_events`. Nothing here estimates or invents download numbers.
"""

from datetime import datetime
from typing import Any

from app.repositories.base import Repository, Row

_VALID_SUB = "status in ('active', 'cancelled') and starts_at <= now() and expires_at > now()"
_VALID_SUB_S = "s.status in ('active', 'cancelled') and s.starts_at <= now() and s.expires_at > now()"


class ReportRepository(Repository):
    # ---- dashboard ----
    def user_stats(self) -> Row:
        return self.one(
            """select count(*) as total,
                      count(*) filter (where is_active) as active,
                      count(*) filter (where role = 'admin') as admins,
                      count(*) filter (where created_at >= now() - interval '7 days') as new_last_7_days,
                      count(*) filter (where created_at >= now() - interval '30 days') as new_last_30_days
               from public.profiles"""
        )

    def subscription_totals(self) -> Row:
        return self.one(
            f"""select count(*) as total_records,
                       count(*) filter (where {_VALID_SUB}) as active_now,
                       count(*) filter (where {_VALID_SUB} and expires_at < now() + interval '7 days') as expiring_in_7_days
                from public.user_subscriptions"""
        )

    def subscribers_by_plan(self) -> list[Row]:
        return self.all(
            f"""select p.id as plan_id, p.name as plan_name,
                       count(s.id) filter (where {_VALID_SUB_S}) as active_subscribers
                from public.subscription_plans p
                left join public.user_subscriptions s on s.plan_id = p.id
                group by p.id, p.name, p.sort_order order by p.sort_order, p.name"""
        )

    def catalog_stats(self) -> Row:
        return self.one(
            """select (select count(*) from public.filter_categories) as categories_total,
                      (select count(*) from public.filter_categories where is_active) as categories_active,
                      (select count(*) from public.filters) as filters_total,
                      (select count(*) from public.filters where is_active) as filters_active"""
        )

    def usage_overview(self) -> Row:
        return self.one(
            """select count(*) filter (where created_at >= now() - interval '7 days') as events_last_7_days,
                      count(*) filter (where created_at >= now() - interval '30 days') as events_last_30_days,
                      count(distinct user_id) filter (where created_at >= now() - interval '7 days') as active_users_last_7_days,
                      count(distinct user_id) filter (where created_at >= now() - interval '30 days') as active_users_last_30_days
               from public.usage_events where created_at >= now() - interval '30 days'"""
        )

    def top_event_types(self, limit: int = 5) -> list[Row]:
        return self.all(
            """select event_type, count(*) as events from public.usage_events
               where created_at >= now() - interval '30 days'
               group by event_type order by events desc, event_type limit %s""",
            [limit],
        )

    def has_events(self, event_type: str) -> bool:
        return bool(self.scalar("select exists (select 1 from public.usage_events where event_type = %s)", [event_type]))

    # ---- reports (range is [start, end) in UTC) ----
    def usage_series(self, start: datetime, end: datetime, event_type: str | None, platform: str | None) -> list[Row]:
        params: list[Any] = [start, end]
        extra = ""
        if event_type:
            extra += " and event_type = %s"
            params.append(event_type)
        if platform:
            extra += " and platform = %s"
            params.append(platform)
        return self.all(
            f"""select (created_at at time zone 'UTC')::date as day, event_type,
                       count(*) as events, count(distinct user_id) as unique_users
                from public.usage_events where created_at >= %s and created_at < %s{extra}
                group by 1, 2 order by 1, 2""",
            params,
        )

    def usage_totals(self, start: datetime, end: datetime, event_type: str | None, platform: str | None) -> Row:
        params: list[Any] = [start, end]
        extra = ""
        if event_type:
            extra += " and event_type = %s"
            params.append(event_type)
        if platform:
            extra += " and platform = %s"
            params.append(platform)
        return self.one(
            f"""select count(*) as total_events, count(distinct user_id) as unique_users
                from public.usage_events where created_at >= %s and created_at < %s{extra}""",
            params,
        )

    def filter_usage(self, start: datetime, end: datetime, event_type: str, limit: int) -> list[Row]:
        return self.all(
            """select f.id as filter_id, f.name as filter_name, count(*) as events, count(distinct e.user_id) as unique_users
               from public.usage_events e join public.filters f on f.id = e.filter_id
               where e.created_at >= %s and e.created_at < %s and e.event_type = %s
               group by f.id, f.name order by events desc, f.name limit %s""",
            [start, end, event_type, limit],
        )

    def registrations_by_day(self, start: datetime, end: datetime) -> list[Row]:
        return self.all(
            """select (created_at at time zone 'UTC')::date as day, count(*) as count
               from public.profiles where created_at >= %s and created_at < %s group by 1 order by 1""",
            [start, end],
        )

    def first_opens(self, start: datetime, end: datetime) -> list[Row]:
        return self.all(
            """select (created_at at time zone 'UTC')::date as day, platform::text as platform, count(*) as first_opens
               from public.usage_events
               where event_type = 'first_open' and created_at >= %s and created_at < %s
               group by 1, 2 order by 1, 2""",
            [start, end],
        )
